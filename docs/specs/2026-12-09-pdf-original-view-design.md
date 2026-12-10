# A PDF the Mac can't lay out, read as its own pages

**Status:** decided 2026-12-09. The owner took every recommendation: PV2 an explicit button, PV4's **Aa** hidden, PV5's hint shown. **C1 (the engine) is built** (#7). **C2 (the offer and the hint) is built** (#8). The owner confirmed both on the phone with the scan the same day.

**Depends on:** musaeum-ios #5 (`Transfer.refused`: after a `422 cannot reflow` the detail screen hides its download button and shows the Mac's reason). This design builds its offer on that state.

## Why

On 2026-12-09 the owner loaded a scanned PDF (3 image-only pages, no text layer; the Mac's `reflow_pdf` answered `fallback`, `no page carries a text layer`) and tried to read it on the phone. The phone can't: it reads a PDF only as the Mac's reflowed EPUB, and a PDF the reflow refuses has no other way in. On the Mac the same book opens in Preview, one gesture away (`../musaeum-macos/docs/invariants/reader.md`, _The original stays reachable_).

About a tenth of the library's PDFs are like this (the Mac's own figure for image-only scans). `tasks.md` → _PDF in the reader_ revives this item "by a book wanted on the phone that is PDF-only", and this test meets that condition.

## What exists today (read off the tree at `29d590e`)

- **The parser already handles PDFs.** `Core/Reader/ReaderHost.swift` builds its `PublicationOpener` with `DefaultPublicationParser(…, pdfFactory: DefaultPDFDocumentFactory())`, so a `.pdf` file already opens as a `Publication`.
- **The navigator is hard-wired to EPUB.** `ReaderHost` constructs `EPUBNavigatorViewController` unconditionally, and `PositionRecorder` is an `EPUBNavigatorDelegate`.
- **The engine is already in the build.** Readium 3.11.0 (`project.yml`, `exactVersion`) ships `PDFNavigatorViewController` in the `ReadiumNavigator` product this app already links, with `PDFKitPDFDocumentFactory` in `ReadiumShared`. Its locators carry `totalProgression` (`PDFViewportCalculator`).
- **The wire needs nothing new.** `GET /api/books/{id}/file?format=pdf` serves the original; `fileSizeBytes` on the book payload is the sum of every book-format file in the book's folder (`../musaeum-macos/electron/main/services/book-files.ts`, `computeFileSizeBytes`), so for a PDF-only book it is the PDF's size exactly, and an upper bound otherwise.
- **Storage needs nothing new.** `DownloadStore.adopt(…, format: "pdf")` stores `{id}.pdf`; a share sends the file the phone holds under its own extension (slice 5).
- **A latent defect this design fixes on the way.** A PDF-only book downloaded before slice 8 is stored as `{id}.pdf`, and its _Read_ button hands that file to the EPUB navigator (`tasks.md` → _PDF in the reader_).

## Scope

In:

- A second engine for one kind of file: a stored `.pdf` opens in Readium's PDF navigator instead of the EPUB one.
- An offer on a refused book: download the original PDF.
- The reader's chrome around that engine: close, title, footer, contents when the PDF has an outline.

Out, deliberately:

- **Reading a reflowable PDF as its original.** A book whose reflow succeeds keeps reading as the reflow. Its position of record is the reflow's (Mac D5), and two engines over one book would split it.
- **PDF typography or layout controls** (scroll versus paginated, fit, spreads). PV4 gives the reason; revived by a scan that reads badly at the default.
- **Text features over a PDF:** Ask, search, selection. A scan has no text, which is why it is here at all.
- **Any change on the Mac or the wire.**

## Decisions

### PV1 — the engine: Readium's `PDFNavigatorViewController`

| Option                                       | For                                                                                                                                                                                                                | Against                                                                                             |
| -------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------- |
| **A. Readium's PDF navigator (recommended)** | Already linked and already parsing; one reader host, one chrome, one gesture model; a `Locator` per page, so the phone reopens where it was; invariant 8 holds because it is the pinned package, used, not patched | `ReaderHost` grows a second navigator type and a second delegate                                    |
| B. Quick Look (`QLPreviewController`)        | Least code; Apple's own viewer                                                                                                                                                                                     | Its own chrome, unlike the reader's; no position at all, so every open starts on page 1; no outline |
| C. PDFKit's `PDFView` directly               | Full control                                                                                                                                                                                                       | Rebuilds what Readium already wraps, beside a Readium host that already does the rest               |

**Recommendation: A.** The capability is already in the build, and the reader keeps one shape.

### PV2 — how the original is offered: an explicit second button _(decided 2026-12-09: explicit)_

Once the detail screen holds `.refused`, the muted line gains a button under it: **Download the original PDF**, with the size when it is exact (`fileSizeBytes` on a book whose `formats` is exactly `["pdf"]`), for example _Download the original PDF (212 MB)_. The download is an ordinary `DownloadPlan.format("pdf")`. Once it lands, the screen is the ordinary downloaded book: _Read_, _Share_, _Remove the download_.

- **Recommended: explicit.** A scan is the largest kind of file in the library. The library's largest book file is 528 MB (`tasks.md` → _Resumable downloads_), and downloads don't resume. A size shown before a tap on a phone is worth one more tap.
- **Alternative: automatic,** as the Mac falls back to Preview. One tap, but the download is the size of the scan, unannounced, right after a refusal.

### PV3 — position: kept on the phone, never sent to the Mac

The original PDF reports **no** `reading.percent`. The reader keeps a local `Locator` (`LocalPositions`, as today), so the phone reopens at the page it left, and nothing is queued or sent.

- **Why not report the fraction?** The Mac's rule is that "the original PDF gets no position" (`../musaeum-macos/docs/invariants/reader.md`, D5). The reflow's fraction is the position of record, and a page fraction from the original is a different coordinate. Today the reflow refused this book, but a later converter can produce one (the Mac's stamp is versioned), and then a page fraction already in `reading.percent` would seed the reflow at the wrong place. On the Mac the book opens in Preview, which reads no position either, so the Mac loses nothing by this.
- **What it costs:** the Mac's _reading_ status and percent don't move when a scan is read on the phone. Revived by wanting a scan's progress on the Mac, which is a Mac-side decision first (D5), not a client one.
- **Invariant 3** ("the fraction is the only position that travels") holds trivially: nothing travels.

### PV4 — the chrome around a PDF

- **Same model as RP1.** The page is full-bleed with the chrome hidden; a tap in the middle toggles it, taps at the edges turn the page, and a downward swipe or ✕ closes the book. Both exits skip the report (PV3) and still write the local position.
- **Footer:** `Page n of N` instead of `Chapter · %`. A scan has no chapters, and a page is what its reader counts by.
- **Contents:** shown when the publication's `tableOfContents` is non-empty (a PDF outline), hidden otherwise.
- **Ask:** hidden. It extracts section text from the EPUB (`ReaderModel+Ask`, `SectionText`), and a scan has no text.
- **Aa** _(decided 2026-12-09: hidden)_: **hidden** in v1. The desktop's typography controls (typeface, size, line height, spacing, Ink or Paper) mean nothing to a fixed page. Readium's `PDFPreferences` (scroll, fit, spread) are a different sheet, deferred until a scan reads badly at the default. The alternative is that sheet now: one more file and three more decisions.

### PV5 — choosing the engine: by the stored file, as a pure rule

A new pure rule `Core/Reader/ReaderEngine.swift` decides `.epub` or `.pdf` from the publication's conformance (`publication.conforms(to: .pdf)`), with the stored file's extension as the tie-breaker. `ReaderHost` builds the navigator it names. The rule is its own file so a test can decide it without a view (AGENTS.md, _Conventions_).

This also fixes the pre-slice-8 defect: a stored `{id}.pdf` stops going to the EPUB navigator.

- **The hint** _(decided 2026-12-09: shown, in C2)_. A book downloaded as `{id}.pdf` before slice 8 may be one the Mac _can_ lay out (`reflow.available` and never refused). Read as its original it gets no travelling position (PV3), though the reflow would. **Recommended:** one muted line on its detail screen, _A readable copy is available: remove the download and download it again_. No automatic swap, because the phone's copy is the user's. The alternative is no hint; the defect fix alone makes the book open.

### PV6 — what stays as it is

Storage (`{id}.pdf` through `adopt`), the downloads shelf (one row per book, whichever file), share-out (sends `.pdf`, slice 5's rule), the cover box (invariant 11), and the wire (invariant 1). Local state stays exactly what invariant 7 lists. The refusal is still the screen's own state, and the original PDF is an ordinary download record.

## Invariants, checked

| Invariant                                          | How this design keeps it                                                         |
| -------------------------------------------------- | -------------------------------------------------------------------------------- |
| 1 — the contract lives in the Mac repo             | No route or field added; `format=pdf` and `fileSizeBytes` are already documented |
| 2 — the wire carries no path                       | Asked for by `id` and `format=pdf`; the local name is `{id}.pdf`                 |
| 3 — the fraction is the only position that travels | Nothing travels from the original (PV3)                                          |
| 5 — the server is never a dependency               | A downloaded original reads with the Mac off, like any download                  |
| 7 — no local library cache                         | No new store; the refusal stays per screen                                       |
| 8 — Readium pinned, never patched                  | Uses `PDFNavigatorViewController` from 3.11.0 as shipped                         |
| Mac D5 — the original PDF gets no position         | PV3                                                                              |

## Acceptance criteria

| #    | Criterion                                                                                                                                      | Decided by                                                                  |
| ---- | ---------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------- |
| AC1  | `ReaderEngine` names `.pdf` for a PDF publication and `.epub` for an EPUB one; an unknown kind is `.epub` (today's behaviour)                  | unit test                                                                   |
| AC2  | A stored `{id}.pdf` opens in `PDFNavigatorViewController`, and a stored `{id}.epub` still opens in `EPUBNavigatorViewController`               | unit test on the host's choice, plus a live probe frame of the scan fixture |
| AC3  | On `.refused`, the detail shows _Download the original PDF_; the size appears exactly when `formats == ["pdf"]` and `fileSizeBytes` is present | unit test on the label rule, plus the owner's frame                         |
| AC4  | That button downloads `format=pdf` and stores `{id}.pdf`; no `format=reflow` request follows it                                                | unit test (`StubURLProtocol`)                                               |
| AC5  | Closing a PDF writes a local position and sends no `PUT …/reading`, and the report queue is unchanged                                          | unit test                                                                   |
| AC6  | Reopening a PDF lands on the page it was closed on                                                                                             | live probe (two opens, `Probe.log` page index)                              |
| AC7  | The footer reads `Page n of N`; Ask and Aa are absent for a PDF and present for an EPUB                                                        | unit test on the chrome's rule, plus a frame                                |
| AC8  | Contents shows a PDF's outline when it has one and is absent when it doesn't                                                                   | unit test, with a fixture PDF that has an outline and one without           |
| AC9  | A pre-slice-8 `{id}.pdf` of a reflowable book opens as its original; the hint shows if PV5's hint is taken                                     | unit test                                                                   |
| AC10 | The downloaded scan reads with the Mac stopped                                                                                                 | live probe, `TAG=offline`                                                   |

Every new case is proven by a scripted break that fails it and no other case (the repo's standing rule). The suite's total moves by exactly the cases added.

**Probe note:** `MUSAEUM_PROBE_OPEN` downloads `preferredFormat` rather than following `DownloadPlan` (`tasks.md`, _Probe gap_). For a PDF-only book that is `pdf`, so the existing probe reaches the original view directly: AC2, AC6 and AC10 need no new probe action. The fixture is the 2026-12-09 scan, regenerated by the session's `make_scan_pdf.py` (three image-only pages, title _A Scanned Book_); the plan should commit that generator under `docs/evidence/pdf-original/`.

## Size, and a split

About ten files:

- `ReaderHost`, a new `ReaderEngine`, `ReaderScreen` and `ReaderChrome`, and `BookDetailScreen`;
- three test files;
- the CHANGELOG, `tasks.md` and AGENTS.md's count.

That is the repo's escalation line, so the plan should be **two slices**:

- **C1 — the engine.** PV1, PV3, PV4 and PV5's routing, without the hint. This alone makes the pre-slice-8 PDFs open and is reachable by the probe.
- **C2 — the offer.** PV2, PV5's hint, and AC3, AC4 and AC9.

## Decided (2026-12-09)

1. **PV2:** an explicit _Download the original PDF (size)_ button.
2. **PV4, Aa:** hidden for a PDF in v1.
3. **PV5, the hint:** shown on a pre-slice-8 PDF of a reflowable book.

## C2 as built

- **The hint needed a fact the spec assumed.** PV5 says "`reflow.available` and never refused", but `reflow.available` is only "a PDF and no EPUB", which a scan also is, and the phone keeps no record of the Mac's verdicts (invariant 7). The owner's call (2026-12-09): **the download record carries the mark.** `DownloadedBook.originalAfterRefusal` is set when the original is fetched from a refusal's offer. The download index is local state invariant 7 already lists, and an index written before the mark existed still decodes (`StoreTests`).
- `Core/Store/OriginalPDFOffer.swift` is the pure rule: the button's label, with the size only when `formats == ["pdf"]`, and whether the hint shows.
- `BookDetailModel.startOriginalDownload` exists only under `.refused`. It is an ordinary `format=pdf` download that marks the record, and a failure returns to the refusal with its offer and a red line (`originalFailure`).
- The refusal line now reads _This PDF can't be laid out for the phone_, since the phone can read it as its original.
- Cases: `OriginalPDFOfferTests` (5) for AC3's label and AC9's hint, `ReflowDetailModelTests` +3 for AC4 and the offer's bounds, and `StoreTests` +1 for the old index.
- **Live probe, 2026-12-09** (`docs/evidence/pdf-original/`, C2 section): AC3, AC4 and AC9 seen on the simulator against an isolated Mac, through the detail's `ACTION=refuse` and `ACTION=original`. The tap itself is the owner's frame.

## C1 as built

- `Core/Reader/ReaderEngine.swift` is the pure rule: the engine, what it may do (`reportsPosition`, `offersAsk`, `offersTypography`), the Mac's fraction dropped for a PDF, and the page a PDF reopens at (`pdfPageIndex`: page P of N is Readium's (P-1)/N, so rounding finds P again).
- `ReaderModel` holds either navigator and opens a PDF at its own position only. `ReaderModel.open(fileURL:)` is the opener, shared by the reader and the tests.
- `ReaderScreen` reports nothing for a PDF on either door, and its footer is `ReaderFooterLabel.page`.
- `ReaderEngineTests` (10 cases) decides AC1, AC5's rule, AC6's page arithmetic, AC7's rule and AC8 against a real three-page PDF with an outline, opened the way the reader opens it. `ReaderFooterLabelTests` gains 2 cases for the page label.
- **Live probe, 2026-12-09** (`docs/evidence/pdf-original/`): AC2, AC5, AC6, AC7, AC8's empty case and AC10 seen on the simulator against an isolated Mac, with the scan fixture. A finger's page turn and the close are still the owner's frame.
