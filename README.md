<div align="center">

<img src="docs/assets/logo.png" alt="Musaeum" width="128" height="128" />

# Musaeum for iOS

**The phone half of your library. Same books, same covers, same reading position — and no cloud in between.**

A reading client for [Musaeum](https://github.com/jasonoh/musaeum-macos). It browses your library over your tailnet, downloads books into its own storage, reads them where the Mac left off, and sends a book the other way, into the Mac's importer.

[![CI](https://github.com/jasonoh/musaeum-ios/actions/workflows/ci.yml/badge.svg)](https://github.com/jasonoh/musaeum-ios/actions/workflows/ci.yml)
[![Security Rating](https://sonarcloud.io/api/project_badges/measure?project=jasonoh_musaeum-ios&metric=security_rating)](https://sonarcloud.io/summary/overall?id=jasonoh_musaeum-ios)
[![License: MIT](https://img.shields.io/github/license/jasonoh/musaeum-ios?color=c9a24d)](LICENSE)
[![Last commit](https://img.shields.io/github/last-commit/jasonoh/musaeum-ios?color=c9a24d)](https://github.com/jasonoh/musaeum-ios/commits/main)
<br />
[![iOS 18+](https://img.shields.io/badge/iOS-18%2B-1c1a17?logo=apple&logoColor=white)](docs/building.md)
[![Swift 6](https://img.shields.io/badge/Swift-6-1c1a17?logo=swift&logoColor=f05138)](docs/building.md)
[![Readium](https://img.shields.io/badge/reader-Readium-1c1a17)](https://github.com/readium/swift-toolkit)
[![XcodeGen](https://img.shields.io/badge/project-XcodeGen-1c1a17)](project.yml)
[![Distribution: build from source](https://img.shields.io/badge/distribution-build%20from%20source-1c1a17)](#-personal-builds)

[Features](#-features) · [Getting started](#-getting-started) · [Where it stands](#-where-it-stands) · [Documentation](#-documentation) · [The Mac app](https://github.com/jasonoh/musaeum-macos)

<br />

<img src="docs/assets/screenshot-library.png" alt="The library as a cover grid" width="280" />&nbsp;&nbsp;&nbsp;&nbsp;<img src="docs/assets/screenshot-reader.png" alt="The reader with its chrome raised" width="280" />

</div>

---

## ✨ Features

|                        |                                  |                                                                                                                                                                                                                                                             |
| ---------------------- | -------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 🔌 **Connect**         | A URL and a token                | Paste what the Mac's Settings shows. The token lives in the Keychain; the check reports the contract version, the book count and whether the library share is mounted.                                                                                      |
| 🗂️ **Library**         | The whole thing, as a cover grid | The Mac's own eight sort orders and full-text search, so the same query returns the same books in the same order on both machines.                                                                                                                          |
| 🔎 **Filters**         | Mirror the Mac's sidebar         | Read status, format, a rating floor, and the library's own authors, series and tags, with the Mac's own counts.                                                                                                                                             |
| 📚 **Shelves**         | The Mac's shelves, on the phone  | Scope the list to a shelf, search and filter inside it, and add or remove a book from its page. A reading queue opens in its own order, and a held cover moves a book to its top or end.                                                                    |
| 📖 **Reader**          | Full-bleed, out of the way       | Tap the middle for contents; tap the edges to turn pages; swipe down to close. Typography matches the desktop: serif or sans, size, line height, spacing, Ink or Paper.                                                                                     |
| 📄 **PDFs**            | Laid out as an EPUB by the Mac   | A book that has a PDF and no EPUB downloads as the Mac's reflow of it, with the Mac's page-count progress while it lays the book out, and opens in the same reader. A PDF stored on the phone opens as its own pages. A PDF the Mac can't lay out says why. |
| ⬇️ **Downloads**       | Readable with the Mac asleep     | A book downloaded to the phone stays readable with the Mac shut or off the network entirely.                                                                                                                                                                |
| 🔁 **Position**        | Travels both ways                | Opens at the fraction the Mac last recorded, and reports back when you close the book — queued while the Mac is away, ordered so a stale reading can never rewind it.                                                                                       |
| ⬆️ **Send to the Mac** | From Files, Safari or Mail       | Pick a book, or share one to Musaeum. It goes through the Mac's own importer; a success shows for a few seconds, and a refusal stays and says why.                                                                                                          |
| 📤 **Share out**       | AirDrop, Mail, Save to Files     | Share a downloaded book under the title and author you know it by, with no extra copy on the phone.                                                                                                                                                         |
| 💬 **Ask**             | About the page you're on         | Ask about the page you're on; a model on the Mac answers, and the sheet says what leaves the Mac before you send.                                                                                                                                           |

## 🚀 Getting started

**You need:** a Mac running [Musaeum](https://github.com/jasonoh/musaeum-macos) with the phone server switched on, both devices on the same tailnet, and — to build this app — Xcode 27+ and XcodeGen.

**1. On the Mac:** open **Settings → Phone access** and turn it on. The row shows the URL and the bearer token.

**2. Build the app:**

```bash
brew install xcodegen
git clone https://github.com/jasonoh/musaeum-ios.git && cd musaeum-ios
xcodegen generate                  # project.yml → Musaeum.xcodeproj (regenerate after adding a file)
open Musaeum.xcodeproj             # then Run on a simulator or your own iPhone
```

**3. On the phone:** open the app, choose **Connect**, paste the URL and the token, and check the connection.

The server binds the tailnet address only, and there is no LAN or public surface. [`docs/building.md`](docs/building.md) has the command-line build and test recipe, signing, and the simulator destination.

## 🔏 Personal builds

There is no App Store build, no TestFlight, and no release to download. This is an app built and run on one person's own devices, signed with the owner's Apple Developer Program team. Xcode's free personal team works too, because the app declares no entitlements, but its provisioning profile **expires after 7 days** and needs one re-run from Xcode to renew. To build for your own device, put your team in `project.yml` and re-run `xcodegen generate`.

## 🧭 Where it stands

The loop works end to end: connect, browse, download, read, report the position back, and send a book to the Mac. Shelves, reading queues, PDF-only books (as the Mac's reflow, or as the original PDF when the Mac can't lay one out) and Ask are built on top of it.

- ⚠️ **A PDF the Mac can't lay out reads as its original, without a travelling position.** A PDF the Mac can't lay out confidently (no text layer, as in a scan, or a layout it doesn't trust; about a tenth of the library's PDFs) says why on its detail screen and offers _Download the original PDF_, with its size when that is exact. A PDF on the phone opens in Readium's PDF navigator, page by page, with its page kept on the phone and never sent to the Mac. That includes a PDF-only book downloaded before the reflow existed; remove it and download it again to get the reflowed EPUB, whose position does travel.
- ⚠️ **Uploads don't resume.** A dropped book download picks up where it stopped, except the Mac's readable copy of a PDF, which starts again. An interrupted upload starts again too. Sending a book the Mac already has adds a second copy, and the phone says so.
- ⚠️ **One book at a time**, and no local library cache: the list on screen comes from the Mac.
- ⚠️ A file that isn't a file on the phone, such as an undownloaded iCloud Drive placeholder, a Photos item or a link, is reported rather than worked around.

[`tasks.md`](tasks.md) is the roadmap, and each deferred item there is revived only by its own stated condition. [`CHANGELOG.md`](CHANGELOG.md) records what changed and why.

## 🧱 The contract is the Mac's

This repo deliberately doesn't restate the wire. The Mac app serves the HTTP surface and owns its description, and this client derives its test fixtures from that document by script, so a field the document doesn't name and the wire doesn't carry fails the suite.

- **[`docs/rest-api.md`](https://github.com/jasonoh/musaeum-macos/blob/main/docs/rest-api.md)** in the Mac repo: routes, payloads, statuses, auth, failure semantics.
- **[`scripts/api-smoke.sh`](https://github.com/jasonoh/musaeum-macos/blob/main/scripts/api-smoke.sh)** in the Mac repo: the contract's executable half, which exercises every route against a live app.

The scripts here look for the Mac repo beside this one at `../musaeum-macos`. If it's elsewhere, set `MUSAEUM_REPO` or `MUSAEUM_DOC` to point at it.

## 🗺️ Layout

```
Musaeum/
  App/                    app entry and the root navigation
  Core/API/               contract models, the strict decoder, the HTTP client, the cover pipeline, the Ask stream
  Core/Store/             settings (Keychain + UserDefaults), downloads and the reflow plan, positions, the report queue, uploads, share staging
  Core/Reader/            the Readium host, typography, the initial-fraction rule, and the Ask session
  Core/Library/           the shelf scope and the header's reveal rule
  Core/Theme/             the palette and the wordmark
  Features/               Connect · Library · Detail · Downloads · Reader · Shared
Tests/MusaeumTests/       the deciders: contract fixtures, strict decoding, the queue, the two writes
Tests/Fixtures/contract/  payloads extracted from the contract document by script
scripts/                  fixture vendoring, and live-probe.sh — the app's own instrument
docs/                     specs, plans, and the frames each slice's live probe produced
```

## 📚 Documentation

| Document                                                    | What's in it                                                                                             |
| ----------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| [`docs/building.md`](docs/building.md)                      | Command-line build and test, signing, pointing the app at the Mac                                        |
| [`docs/what-works-today.md`](docs/what-works-today.md)      | The slice-by-slice account of what was built, frozen at slice 6b with slice 8 (PDFs) and Ask appended    |
| [`docs/specs/`](docs/specs/) · [`docs/plans/`](docs/plans/) | The client's own design (decisions CD1–CD8 and the measurements behind them) and the plan for each slice |
| [`docs/evidence/`](docs/evidence/)                          | The frames each slice's live probe produced, with the numbers beside them                                |
| [`tasks.md`](tasks.md) · [`CHANGELOG.md`](CHANGELOG.md)     | The roadmap and the history                                                                              |
| [`AGENTS.md`](AGENTS.md)                                    | The agent brief: invariants, gates and when to stop                                                      |

## 📄 License

[MIT](LICENSE) © 2026 Jason I. Oh, the same licence as the [Mac app](https://github.com/jasonoh/musaeum-macos).
