# Building and pointing it at the Mac

> Moved verbatim from `README.md` when the README was cut down to a front page; headings were promoted one level and nothing else changed. The README keeps the short version.

## Build and run

```bash
xcodegen generate          # project.yml → Musaeum.xcodeproj (committed output; regenerate after adding a file)
open Musaeum.xcodeproj     # or, from the command line — name the simulator and its OS:
DEST='platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0'   # not an id: every Mac gives its simulators different ones
xcodebuild -project Musaeum.xcodeproj -scheme Musaeum -destination "$DEST" build
xcodebuild -project Musaeum.xcodeproj -scheme Musaeum -destination "$DEST" test
```

`OS=` is required: a name alone can fail with _Unable to find a device_. If this one does, `xcrun simctl list devices available` shows what the Mac has.

**On your phone:** connect it, open the project in Xcode, pick the phone as the run destination and press Run. See [Signing](#signing) for the team.

Requires Xcode 27+, XcodeGen (`brew install xcodegen`), and **the Mac app running with its server switched on** (Settings → Phone access) for anything that touches the network.

## CI

`.github/workflows/ci.yml` runs two jobs on every pull request and on every push to `main`. `test` runs on GitHub's `xcode-27` image (Xcode 27.2):

1. Installs XcodeGen 2.46.0 from its release, checked against a pinned SHA-256.
2. Regenerates the project and fails if `Musaeum.xcodeproj` differs from what `project.yml` produces — the committed project must be `project.yml`'s output.
3. Resolves the simulator by name **and** runtime to an id (iPhone 18 Pro on iOS 27.0, the device named above), then runs `xcodebuild … -derivedDataPath DD test`, the same command as the recipe above.

`sonar` scans the source with SonarQube Cloud (`sonar-project.properties` says what is analysed). On a pull request it then runs `scripts/sonar-security-gate.ts`, which fails the job on a new security issue or an unreviewed hotspot: fix it, or mark it in Sonar with a reason and re-run the job. Sonar's own check on the pull request is information, not a gate.

The `main` ruleset requires `test` and `sonar` to pass before a pull request merges. The contract fixtures under `Tests/Fixtures/contract/` are what the suite decodes; CI does not re-extract them from the Mac repo's `docs/rest-api.md`, so a contract change still reaches this repo by running `scripts/vendor-contract-fixtures.sh`.

## Signing

Nothing here is set up to distribute: **no App Store, no TestFlight, no Ad Hoc or Enterprise profile, no notarisation.** This is an app built and run on one person's own simulator and phone — treat every build of it as unsuitable for anyone else's device.

`project.yml` sets `CODE_SIGN_STYLE: Automatic` with the owner's **Apple Developer Program team** in `DEVELOPMENT_TEAM`, which is what lets a _device_ build get past _"Signing for Musaeum requires a development team"_; simulator builds ignore it. The profile lasts **a year**. This app declares no entitlements, so a free personal team also works, but its profile **expires after 7 days** and the app then refuses to launch until it is re-run once from Xcode. To build for your own device, put **your** team in `project.yml` and re-run `xcodegen generate`.

**Changing teams means a fresh install.** iOS will not update an app signed by one team with a build from another, so delete the old app first. Open it once with the Mac reachable before you do, so queued progress is sent; its downloads, reader settings and phone-only positions (a PDF read as its original) go with it, and the URL and token have to be entered again.

## Pointing it at the Mac

1. In Musaeum on the Mac: **Settings → Phone access**, turn it on. The row shows the URL to type into the phone and the bearer token beside it.
2. In this app: **Connect** — paste the URL and the token, then check the connection. The health payload names the contract version, the app version, the number of books and whether the library share is mounted.

The phone must be on the same tailnet as the Mac. The server binds the tailnet address only; there is no LAN or public surface.
