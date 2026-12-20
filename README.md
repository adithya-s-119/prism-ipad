# Prism for iPad

A native SwiftUI iPad client for YouTube Music, ported from [Prism](https://github.com/Yigder/Prism) by Yigder. Free software under the GPL-3.0-or-later license; not affiliated with Google, YouTube or YouTube Music.

## What's in v1

- **Search** YouTube Music for songs, albums, artists and playlists; tap a result to play it, or open albums/artists/playlists as collection pages.
- **Home**: YouTube Music shelves from the InnerTube home feed (playlist/album/artist cards and tracks), with a recently-played fallback when the feed is empty.
- **Playback** with AVPlayer: background audio, lock-screen and Control Center controls (play/pause, next/previous, scrub), seek bar, queue with play-next/add-to-queue, shuffle and repeat (off/all/one), automatic advance, and one automatic re-resolve if a stream URL is refused (403).
- **Synced lyrics** from LRCLIB: automatic match by cleaned title, artist and duration, line-by-line highlighting synced to playback, tap a line to seek, plus a manual "Search lyrics" picker.
- **Library on device**: liked songs, local playlists (create, add from any track's menu, swipe to remove, delete), and recently played history, saved as JSON in Application Support.
- **Optional YouTube Music sign-in**: paste a `Cookie` header from music.youtube.com; it is stored only in the iPad Keychain and loads your YouTube Music liked music and playlists in Library. Everything plays signed out too.
- **Settings**: account status / sign in / sign out, synced lyrics toggle, audio quality (High = best audio/mp4 ~128 kbps, Normal = smaller stream), about screen.
- **Liquid Glass** on iPadOS 26: glass mini player pill, glass transport controls grouped in a `GlassEffectContainer`, glass lyrics/queue panel, glass search bar and settings cards over a purple-to-black gradient, with a blurred artwork backdrop in Now Playing. On iPadOS 17–25 the same views fall back to `.ultraThinMaterial` cards. iPad-first layout (side-by-side artwork and controls/lyrics in landscape, stacked in portrait).
- **Not in v1**: downloads/offline storage, Sing (vocal removal), Canvas, Replay/Rewind, on-device mixes, Chromecast, phone↔computer sync, Spotify import, widgets.

## Install on iPad (no Mac needed)

1. On the iPad, open the [nightly release](https://github.com/adithya-s-119/prism-ipad/releases/tag/nightly) in Safari and download `Prism.ipa` — direct link: <https://github.com/adithya-s-119/prism-ipad/releases/download/nightly/Prism.ipa>. You can also download it on a PC and transfer it to the iPad's Files app.
2. Make sure AltServer is running on a Windows PC on the same Wi-Fi network as the iPad.
3. Open AltStore → My Apps → **+** → choose `Prism.ipa`. AltStore signs it with your Apple ID and installs it.
4. A free Apple ID signs apps for 7 days; AltStore refreshes them automatically while AltServer is running on the same network. An Apple Developer Program account extends that to a year.
5. First launch needs internet. To bring in your YouTube Music library: Settings → paste the `Cookie` header for `music.youtube.com` (browser developer tools → Network → request headers) → **Sign in**.

## Build (no Mac needed)

Every push builds the app on a GitHub Actions `macos-latest` runner: it selects the newest Xcode (26.x, iOS 26 SDK), runs the `PrismKit` unit tests with `swift test --package-path ios/PrismKit`, generates the Xcode project with XcodeGen, archives the app unsigned, packages `Prism.ipa`, and uploads it as the `Prism-ipa` artifact. Pushes to `main` also refresh the rolling [nightly release](https://github.com/adithya-s-119/prism-ipad/releases/tag/nightly) with the latest `Prism.ipa`.

- Artifact: GitHub → Actions → latest `iOS` run → Artifacts → `Prism-ipa`.
- Or from the command line: `gh run download <run-id> -n Prism-ipa -D dist`.
- Manually: `gh workflow run iOS --ref main`.

## Development loop

All development happens on Windows without a Mac: edit → commit → push → `gh run watch <id> --exit-status` → on failure `gh run view <id> --log-failed`, fix, repeat. `ios/scripts/build_ipa.sh` does the XcodeGen + `xcodebuild archive` + IPA packaging step that CI runs.

## Layout

```
.github/workflows/ios.yml      macOS CI: tests, unsigned IPA, artifact, nightly release on main
ios/project.yml                XcodeGen spec (generates PrismIpad.xcodeproj on CI)
ios/PrismKit/                  local Swift package: InnerTube client/parsers, stream resolver,
                               Lyrics (LRCLIB + LRC), LibraryStore, Queue + unit tests/fixtures
ios/PrismIpad/                 SwiftUI app: AppModel, CookieStore (Keychain), PlaybackController
                               (AVPlayer, Now Playing, remote commands), Liquid Glass helpers, views
ios/scripts/build_ipa.sh       xcodebuild archive (unsigned) → Payload/Prism.app → Prism.ipa
docs/superpowers/              design spec and implementation plan
```

## Credits and license

Prism for iPad is a clean-room Swift reimplementation inspired by [Prism](https://github.com/Yigder/Prism) by Yigder. Licensed under GPL-3.0-or-later (see [LICENSE](LICENSE)). Music, artwork, lyrics and the YouTube and YouTube Music names belong to their respective owners; this project is not affiliated with Google, YouTube or YouTube Music.
