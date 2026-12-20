# Prism for iPad

A native SwiftUI iPad client for YouTube Music, ported from [Prism](https://github.com/Yigder/Prism) by Yigder. Free software under the GPL-3.0-or-later license; not affiliated with Google, YouTube or YouTube Music.

## Build (no Mac required)

Every push builds the app on a GitHub Actions macOS runner: it runs the `PrismKit` unit tests, archives the app unsigned, packages `Prism.ipa`, and uploads it as the `Prism-ipa` artifact. Pushes to `main` also refresh the rolling [nightly release](https://github.com/adithya-s-119/prism-ipad/releases/tag/nightly) with the latest `Prism.ipa`.

- Artifact: GitHub → Actions → latest `iOS` run → Artifacts → `Prism-ipa`.
- Or from the command line: `gh run download <run-id> -n Prism-ipa -D dist`.

## Install on iPad (AltStore, no Mac)

1. On the iPad, open the [nightly release](https://github.com/adithya-s-119/prism-ipad/releases/tag/nightly) in Safari and download `Prism.ipa`, or transfer the IPA to the iPad's Files app.
2. Make sure AltServer is running on a Windows PC on the same Wi-Fi network as the iPad.
3. Open AltStore → My Apps → **+** → choose `Prism.ipa`. AltStore signs it with your Apple ID and installs it.
4. A free Apple ID signs apps for 7 days; AltStore refreshes them automatically while AltServer is running on the same network.
