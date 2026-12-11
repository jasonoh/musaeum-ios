import Foundation

/// A book file part-way down: where its bytes are, how many there are, and the
/// whole file's size as the Mac first gave it.
struct PartialDownload: Equatable, Sendable {
    let url: URL
    let have: Int
    let total: Int
}

/// The book files the phone has started and not finished, kept so the next try
/// asks the Mac for the rest instead of starting again (resumable downloads,
/// decided 2026-12-10).
///
/// **Resuming is trusted on the total alone.** The Mac's book-file route sends no
/// `ETag` or `Last-Modified` (`../musaeum-macos/docs/rest-api.md` → _Resumable
/// downloads_), so nothing proves the file is the one that was started. What the
/// phone can check is the size: every `206` carries `Content-Range: bytes
/// N-M/<total>`, and a total that differs from the first response's, or a start
/// that is not the bytes already held, throws the partial away and starts over. A
/// file that changed and kept its exact size is the one case this misses, and the
/// owner accepted it rather than move the wire.
///
/// **A partial outlives the tap that started it**, so leaving the screen or the
/// app keeps it for the next tap. It goes when the book finishes, when a check
/// above refuses it, or seven days after its last byte arrived (`sweep`, run at
/// launch).
///
/// Each partial is two files, named by book id and format like the finished copy
/// (invariant 2): `<id>.<format>.part`, the bytes, and `<id>.<format>.total`, the
/// size as text.
struct PartialDownloads: Sendable {
    let directory: URL

    /// How long a partial is kept after its last byte arrived.
    static let maxAge: TimeInterval = 7 * 24 * 60 * 60

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// A store nobody keeps: what a caller without one resumes into, so its own
    /// retries still pick up where a dropped attempt stopped.
    static func temporary() -> PartialDownloads {
        PartialDownloads(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("partial-\(UUID().uuidString)", isDirectory: true)
        )
    }

    private func name(_ id: String, _ format: String) -> String {
        "\(id).\(format)".replacingOccurrences(of: "/", with: "_")
    }

    func bytesURL(id: String, format: String) -> URL {
        directory.appendingPathComponent(name(id, format) + ".part")
    }

    private func totalURL(id: String, format: String) -> URL {
        directory.appendingPathComponent(name(id, format) + ".total")
    }

    /// The partial for this book and format, or nil. One that cannot be trusted —
    /// its total missing, more bytes than its total, or older than `maxAge` — is
    /// removed here and answers nil, so the caller starts over.
    func existing(id: String, format: String, now: Date = Date()) -> PartialDownload? {
        let bytes = bytesURL(id: id, format: format)
        let manager = FileManager.default
        guard
            let attributes = try? manager.attributesOfItem(atPath: bytes.path),
            let have = attributes[.size] as? Int,
            let modified = attributes[.modificationDate] as? Date,
            let text = try? String(contentsOf: totalURL(id: id, format: format), encoding: .utf8),
            let total = Int(text),
            total >= 0, have <= total,
            now.timeIntervalSince(modified) <= Self.maxAge
        else {
            discard(id: id, format: format)
            return nil
        }
        return PartialDownload(url: bytes, have: have, total: total)
    }

    /// Start this book over: an empty file, and the total it is expected to reach.
    func begin(id: String, format: String, total: Int) throws -> URL {
        let bytes = bytesURL(id: id, format: format)
        let manager = FileManager.default
        if manager.fileExists(atPath: bytes.path) { try manager.removeItem(at: bytes) }
        guard manager.createFile(atPath: bytes.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try String(total).write(to: totalURL(id: id, format: format), atomically: true, encoding: .utf8)
        return bytes
    }

    /// A finished partial, handed over: its bytes move to a file of the caller's
    /// and the record goes.
    func finish(id: String, format: String) throws -> URL {
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).\(format)")
        try FileManager.default.moveItem(at: bytesURL(id: id, format: format), to: target)
        discard(id: id, format: format)
        return target
    }

    func discard(id: String, format: String) {
        try? FileManager.default.removeItem(at: bytesURL(id: id, format: format))
        try? FileManager.default.removeItem(at: totalURL(id: id, format: format))
    }

    /// Every partial whose last byte is older than `maxAge` removed, and every
    /// half of a pair whose other half is gone. Age is the bytes file's: the
    /// total is written once, at the start, and says nothing about progress.
    func sweep(now: Date = Date()) {
        let manager = FileManager.default
        guard let names = try? manager.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasSuffix(".part") {
            let url = directory.appendingPathComponent(name)
            let total = url.deletingPathExtension().appendingPathExtension("total")
            let modified = (try? manager.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
            let stale = modified.map { now.timeIntervalSince($0) > Self.maxAge } ?? true
            if stale || !manager.fileExists(atPath: total.path) {
                try? manager.removeItem(at: url)
                try? manager.removeItem(at: total)
            }
        }
        for name in names where name.hasSuffix(".total") {
            let url = directory.appendingPathComponent(name)
            let bytes = url.deletingPathExtension().appendingPathExtension("part")
            if !manager.fileExists(atPath: bytes.path) { try? manager.removeItem(at: url) }
        }
    }
}

/// What a failed download says about the bytes it kept.
enum DownloadProgressText {
    /// " — 312 MB of 528 MB kept; Download picks up from there", appended to the
    /// failure's own sentence so the reason is still said first.
    static func kept(_ partial: PartialDownload) -> String {
        let have = ByteCountFormatter.string(fromByteCount: Int64(partial.have), countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: Int64(partial.total), countStyle: .file)
        return " — \(have) of \(total) kept; Download picks up from there"
    }
}
