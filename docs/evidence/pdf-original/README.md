# C1 — a stored PDF read as its own pages

Live probe of 2026-12-09, `feat/pdf-original-engine`, against an isolated Mac 0.11.1 (scratch profile on `127.0.0.1:8791`, never the owner's library). Design: `docs/specs/2026-12-09-pdf-original-view-design.md`.

**The fixture** is `make-scan-pdf.py` (`python make-scan-pdf.py out.pdf`, needs Pillow; the Mac's sidecar venv has it): three image-only pages, 464,479 bytes, no text layer. The Mac's `reflow_pdf` answers `fallback`, _no page carries a text layer_, so the phone can't get a reflow of it. The probe's `MUSAEUM_PROBE_OPEN` downloads `preferredFormat`, which for this PDF-only book is `pdf`, so the probe reaches the original view directly.

Before the first run the Mac's row for the scan was set to `0.42` through `PUT /api/books/{id}/reading`, so a reader that wrongly took the Mac's fraction would open on page 2.

| Run           | What it decides                                                        | The probe's own lines                                                                                                                     | Frame             |
| ------------- | ---------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------- | ----------------- |
| `pdf-read`    | AC2: the PDF navigator; PV3: the Mac's 0.42 unused                     | `probe downloaded … format=pdf serverPercent=0.42`, `reader opened … engine=pdf requested=nil local=nil server=nil`, `reader page=1 of=3` | `pdf-read.png`    |
| `pdf-chrome`  | AC7: footer `Page n of N`, no Aa, no Ask; AC8: no outline, no contents | `probe reader=chrome chapter=nil toc=0`                                                                                                   | `pdf-chrome.png`  |
| `pdf-reopen`  | AC6: the phone's position reopens at its page                          | `positions.json` seeded to `2/3`; `requested=0.6666666666666666`, `reader page=3 of=3`                                                    | `pdf-reopen.png`  |
| `pdf-write`   | AC5: nothing reported                                                  | `probe write: a PDF reports no position`; the Mac's row after: `reading\|0.42\|2026-12-10T00:20:17.428Z` (unchanged)                      | —                 |
| `epub-chrome` | The EPUB path is unchanged                                             | `engine=epub`; Aa, Ask and the percent all present                                                                                        | `epub-chrome.png` |
| `pdf-offline` | AC10: the Mac stopped (quit through `app.quit`)                        | `probe offline id=… bytes=464479`, `engine=pdf … local=0.6666666666666666`, `reader page=3 of=3`                                          | —                 |

**One thing seen and left, then fixed (2026-12-10):** on every open at a page other than the first, Readium reports page 1 once before it reaches the initial page (`reader page=1 of=3`, then `page=3 of=3`). The phone recorded both, so for that instant the stored position was page 1, and a close in that window would reopen on page 1; nothing reaches the Mac either way. `PDFOpeningReport` now drops that one report: only the first report of an open, only page 1, only when the open asked for a later page. Re-probed against an isolated Mac 0.11.2 on `127.0.0.1:8791` with the same scan: a fresh open recorded `reader page=1 of=3` as before; with `positions.json` set to 2/3 the reopen logged `requested=0.6666666666666666`, `reader skipped the opening page=1 report`, `reader page=3 of=3`, and `positions.json` still held `position 3` afterwards. **Not decided by a run:** a later real turn back to page 1 being recorded (it needs a tap); the rule clears on the first report of every open, which the unit cases decide for the rule but not for its wiring.

**Not decided here:** a page turn by a finger, and the close by swipe or ✕, need a tap — the owner's frame.

## C2 — the offer and the hint

Live probe of 2026-12-09, `feat/pdf-original-offer`, against the same isolated Mac and scan. `ACTION=refuse` and `ACTION=original` are the detail screen's own instrument (`BookDetailScreen.runOriginalProbe`), since `simctl` can tap no button.

| Run            | What it decides                                                        | The probe's own lines                                                                                                   | Frame            |
| -------------- | ---------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------- | ---------------- |
| `pdf-hint`     | AC9: an unmarked stored PDF of a reflowable book shows the hint        | the scan as C1's probe stored it, by `preferredFormat` and so unmarked, the way a pre-slice-8 download is               | `pdf-hint.png`   |
| `pdf-refuse`   | AC3: the refusal offers _Download the original PDF (464 KB)_           | `reflow refused … no page carries a text layer`, `probe: refuse … transfer=refused(…)`                                  | `pdf-refuse.png` |
| `pdf-original` | AC4: the offer downloads `format=pdf`, stores `{id}.pdf`, and marks it | `downloaded … format=pdf bytes=464479 cover=7912 original=true`, `probe: original … transfer=done file=….pdf mark=true` | —                |
| `pdf-marked`   | PV5: the marked original shows no hint on a fresh open                 | `downloads.json`: `("….pdf", True, 464479)`                                                                             | `pdf-marked.png` |

Before `pdf-refuse` the scan's record and file were removed from the simulator's container with the app stopped, so the detail had no download to show.
