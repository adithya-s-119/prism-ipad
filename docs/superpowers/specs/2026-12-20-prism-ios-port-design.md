# Prism for iPad — v1 design

Date: 2026-12-20
Status: Approved (approach + design agreed in conversation)

## Intent and why

Prism (https://github.com/Yigder/Prism) is a free, open-source YouTube Music client for
Android (Kotlin, Jetpack Compose, ~402k lines). There is no iOS version. The user wants an
iPad app that brings Prism's core experience to their own iPad, and has **no Mac** of any
kind. They already use AltStore (Apple ID sideloading) on the iPad with AltServer on their
Windows PC.

The goal of v1 is a native iPad app that is genuinely usable day-to-day for listening to
YouTube Music: find music, play it in the background, see synced lyrics, and keep a local
library — built, compiled, and packaged entirely without a Mac.

## Goals

- Native SwiftUI iPad-first app (iPadOS 17+), target device `iphoneos`, bundle id
  `com.prism.music.ios`.
- **Liquid Glass** look on iPadOS 26: floating controls and panels (mini player, Now
  Playing transport, lyrics/queue panels, sidebar/toolbar chrome) use the system glass
  materials (`glassEffect`, `GlassEffectContainer`, glass button styles). On iPadOS 17–25
  the same views fall back to `.ultraThinMaterial` panels behind
  `#available(iOS 26.0, *)` gates, keeping one code path.
- Search YouTube Music (songs, videos, albums, artists, playlists) and play audio/video
  streams from YouTube's InnerTube API.
- Home feed when signed in; a useful search-first home when signed out.
- Playback: background audio, lock screen / Control Center controls (play, pause, next,
  previous, scrub), queue, repeat/shuffle.
- Synced lyrics (line-level LRC) from LRCLIB, with auto-match by title/artist/duration and
  manual re-search.
- Library kept on device: liked songs, playlists, play history.
- Optional sign-in by pasting a YouTube Music cookie (Prism's own "Use cookie" path),
  stored in the iOS Keychain; signed-out use remains fully functional.
- Fully automated build pipeline: GitHub Actions macOS runner compiles the app, runs unit
  tests, packages an unsigned `.ipa`, and uploads it as an artifact. An unsigned `.ipa`
  is installed via AltStore on iPad.

## Non-goals (v1)

- Downloads / offline storage, Sing (vocal removal), Canvas, Replay/Rewind, on-device
  mixes, Chromecast, phone↔computer sync, Spotify import, widgets, Android-Auto/TV
  equivalents.
- App Store submission, TestFlight, or paid-account signing.
- Feature parity with Android Prism.
- Any local macOS/Xcode-only workflow.

## Constraints

- Development happens on Windows (`D:\projects\opencode\prism Ipad`). No Xcode or Swift
  toolchain locally: Swift cannot be compiled on the dev machine. Every compile/test
  happens on GitHub Actions macOS runners.
- Built with the latest stable Xcode (26+, iOS 26 SDK) on `macos-latest` so Liquid Glass
  APIs compile; deployment target stays iOS 17 with availability-gated glass helpers.
- GitHub CLI is authenticated as `adithya-s-119` with `workflow` scope.
- Free Apple ID signing through AltStore: installed apps expire after 7 days; AltStore
  refreshes them while AltServer runs on the Windows PC. App must be re-signed via AltStore
  after each new IPA.
- Upstream Prism is GPL-3.0-or-later. The iOS port is a clean-room Swift reimplementation
  of the app's ideas and public API usage, distributed under GPL-3.0-or-later with credit
  to Yigder/Prism.
- Upstream source is kept locally at `upstream/Prism` for reference only (git-ignored;
  never pushed to the port's repository).

## Approaches considered

1. **Native SwiftUI + GitHub Actions macOS runner (chosen).** Rewrite the UI and the needed
   engine pieces in Swift. Compile/package on GitHub-hosted macOS runners; download the
   unsigned IPA and install with AltStore. Best iPad look and feel, real native background
   audio/lock-screen integration, no Mac required, free for a public repo.
2. **Kotlin Multiplatform + Compose Multiplatform** (share `:core`, rebuild UI in Compose
   MP for iOS). More code reuse in theory, but `:core` depends on JVM-only libraries
   (NewPipeExtractor, Rhino, kuromoji, OkHttp/Java APIs), Android app code is Media3/Room
   bound, and Compose MP iOS still needs macOS/Xcode to build. Large migration cost for
   little reuse.
3. **PWA (web app installed from Safari).** No Apple tooling at all, instant on iPad, but
   not an IPA; Safari limits background audio, offline, and native controls.
4. **Borrow friend's Mac / rent cloud Mac.** Possible build hosts, but not needed: GitHub
   Actions provides the macOS build machine with zero hardware dependency. Cloud Mac adds
   cost; friend's Mac adds coordination.

Build host decision: GitHub Actions `macos-latest` runner. Repo decision: new repository
under `adithya-s-119` (public to keep macOS minutes free), workspace root as its content,
`upstream/` ignored.

## Design

### Repository layout

```
.github/workflows/ios.yml      # macOS CI: generate project, build, test, package IPA, upload artifact
docs/superpowers/specs/…       # this design doc + plan
ios/
  project.yml                  # XcodeGen spec (source of truth for the Xcode project)
  PrismKit/                    # local Swift package: platform-agnostic logic, `swift test`-able on macOS
    Package.swift
    Sources/PrismKit/          # models, InnerTube client/parsers, stream resolver (JavaScriptCore),
                               # LRCLIB lyrics + LRC parser, LibraryStore, Queue, cookie normalization
    Tests/PrismKitTests/       # unit tests + recorded JSON/JS fixtures
  PrismIpad/
    App/                       # PrismIpadApp, AppModel, RootView
    Player/                    # PlaybackController (AVPlayer), NowPlaying info, remote commands, audio session
    Store/                     # CookieStore (Keychain)
    UI/                        # Home, Search, Library, Collection, Now Playing, Lyrics, Queue, Settings
    Resources/                 # Assets.xcassets (AppIcon)
  scripts/build_ipa.sh         # xcodebuild archive (unsigned) → Payload/*.app → Prism.ipa
README.md                      # how to build in CI, download IPA, install via AltStore
```

Logic lives in `PrismKit` (Foundation + JavaScriptCore only) so CI can run `swift test` quickly
without a simulator or hosted test target; the app target adds SwiftUI and AVFoundation.

The Xcode project is generated on the runner by XcodeGen from `project.yml` (no
hand-maintained `.xcodeproj` in git).

### Engine (Swift)

- **InnerTubeClient** — POST JSON to `https://music.youtube.com/youtubei/v1/*` with the
  web (`WEB_REMIX`) client context and API key, optional `Cookie` header when signed in.
  Endpoints used in v1: `search`, `browse` (home, library, playlists, artist, album),
  `player`, `next` (queue/related), `like/like`, `like/removelike` (signed-in only).
  Response parsing is lenient (walk `MusicShelfRenderer` / `MusicTwoRowItemRenderer` /
  `MusicResponsiveListItemRenderer` trees by key paths rather than strict Codable models
  for every renderer) and covered by unit tests against trimmed recorded JSON fixtures.
- **StreamResolver** — from `player` response video formats, pick best audio-only (or
  muxed fallback) format within a size/bitrate preference; resolve `signatureCipher` /
  `n` parameter via the player JS using `JavaScriptCore` (`JSContext`), caching the
  decoded function per player URL. Fallback: `&range=`-style URL directly when no cipher.
  Unit tests cover URL selection and cipher assembly (pure Swift parts); JS execution is
  tested in CI on the simulator.
- **LyricsClient** — `https://lrclib.net/api/get` by track/artist/album/duration, then
  `/api/search` fallback; parse LRC into `[LyricLine(start, text)]`; handle
  synced/unsynced. (Word-level lyrics and Sing are out of scope.)
- **Models** — `Track`, `Album`, `Artist`, `Playlist`, `HomeSection`, `SearchResult`.

### State and storage

- `AppModel` (`@MainActor @Observable`) owns engine clients, `LibraryStore`,
  `PlaybackController`, and auth state.
- `LibraryStore` persists liked tracks, local playlists, and recent plays as Codable JSON
  in Application Support (small, synchronous, testable). History capped at 500 entries.
- `CookieStore` stores the pasted cookie string in the Keychain
  (`kSecClassGenericPassword`), never in UserDefaults or logs.

### Playback

- `AVPlayer` with `AVAudioSession` category `.playback` for background audio.
- `MPNowPlayingInfoCenter` metadata (title, artist, artwork, duration) and
  `MPRemoteCommandCenter` handlers (play/pause/toggle, next, previous, changePlaybackPosition).
- `Info.plist`: `UIBackgroundModes = [audio]`, ATS unchanged (all endpoints HTTPS).
- Queue model with play-next/play-last, repeat off/all/one, shuffle. Auto-advance on
  `AVPlayerItemDidPlayToEndTime`.
- Stream URL expiry handling: on 403/failed item, re-resolve the stream once and resume at
  the same time.

### UI (iPad-first SwiftUI)

- `NavigationSplitView` with a sidebar (Home, Search, Library, Settings) and a detail
  column; Now Playing presented as a full-screen cover with a floating glass mini-player
  bar above the bottom edge. Portrait + landscape; Stage Manager-friendly sizing.
- **Liquid Glass:** `Glass.swift` provides `GlassSurface` (Liquid Glass `glassEffect` on
  iPadOS 26, `.ultraThinMaterial` fallback below) and availability-gated glass button
  style helpers. Mini-player bar, Now Playing artwork/controls, transport cluster
  (`GlassEffectContainer`), lyrics and queue panels, and sidebar/toolbar chrome sit on
  glass; content lists stay on standard backgrounds for legibility.
- **Home** — signed out: search field + recent searches + local history; signed in:
  InnerTube home shelves (quick picks, mixes, albums) with horizontal carousels.
- **Search** — debounced query; sections for songs, albums, artists, playlists; tap song
  to play; context menu for like/queue/play next.
- **Library** — liked songs, local playlists (create, rename, add/remove tracks), history.
- **Now Playing** — large artwork, title/artist, seek bar, transport controls, queue list,
  lyrics panel with line highlighting driven by playback time; toggle between queue and
  lyrics.
- **Settings** — account (paste cookie, sign out, status), lyrics on/off, audio quality
  preference, about (version, GPL credit, link to upstream Prism).

### CI, packaging, and install

- `.github/workflows/ios.yml` triggered on push/PR/manual (`workflow_dispatch`):
  1. `brew install xcodegen` (cached if easy) → `xcodegen generate` in `ios/`.
  2. `xcodebuild build` for `iphonesimulator` + `xcodebuild test` on an available iPad
     simulator (unit tests only).
  3. `scripts/build_ipa.sh`: `xcodebuild archive` for `generic/platform=iOS` with
     `CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""` into a
     Release configuration; copy `Payload/PrismIpad.app` into a zip named
     `Prism-<run_number>.ipa`.
  4. Upload IPA artifact (`actions/upload-artifact`) and attach to a rolling GitHub
     Release (e.g. tag `nightly`) so the user can download it in Safari on the iPad
     without a PC, or I fetch it with `gh run download`.
- Install: user opens the IPA in AltStore (share sheet/Files → AltStore, or via AltServer
  on PC); AltStore signs with free Apple ID and installs. 7-day expiry refreshed by
  AltStore/AltServer.
- Iteration loop: I edit Swift → push → `gh run watch` → read failing logs →
  fix → repeat; on green, `gh run download` and hand user the IPA.

### Verification

- **Verification (CI flow):** unit tests run with `swift test --package-path ios/PrismKit`; the
  app is compiled/archived with `xcodebuild`. CI is the compiler and test runner for
  LRC parsing, stream URL/cipher assembly, InnerTube JSON parsing fixtures, Queue logic,
  and LibraryStore persistence.
- Runtime behaviour verified by the user on the iPad: launch, search, play, background
  audio, lock-screen controls, lyrics sync, cookie sign-in, AltStore install/update.

## Left to the builder

- Everything above is greenfield: repository setup, XcodeGen project, Swift sources,
  tests, CI workflow, IPA script, README.
- Exact InnerTube client parameters/keys and stream-decipher JS handling are to be
  implemented and iterated against real responses in CI tests/fixtures and on-device
  feedback.
