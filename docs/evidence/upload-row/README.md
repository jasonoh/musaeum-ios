# The upload row: plain words, and a success that clears itself

Live probe of 2026-12-09, `fix/upload-copy`, against an isolated Mac 0.11.1 (scratch profile on `127.0.0.1:8791`). `TAG=upload-burst WAIT=0 UPLOAD=<The Partnership.epub>`, a book the scratch library already held, with a simulator screenshot every second from launch.

| Frame                     | What it shows                                                                                                                                |
| ------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `upload-duplicate-4s.png` | **Sent to the library** — _"The Partnership" is in your library. You already had "The Partnership", so it's there twice now._ No match type. |
| `upload-cleared-6s.png`   | The row gone on its own, about four seconds after the `201`.                                                                                 |

The probe's own lines: `upload added id=f1f39967-… title=The Partnership bytes=4769 ms=50 duplicate=title_author:4a544f9d-…`, then `upload row cleared after a success`. An earlier run with `Wickedness.epub` (an `isbn` duplicate) logged the same pair.
