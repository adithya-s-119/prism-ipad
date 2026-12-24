import SwiftUI
import PrismKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("lyricsEnabled") private var lyricsEnabled = true
    @AppStorage("romanizeLyrics") private var romanizeLyrics = false
    @AppStorage("progressBarStyle") private var progressBarStyle = PrismProgressStyle.hairline.rawValue
    @AppStorage("playerSkin") private var playerSkin = PlayerSkin.apple.rawValue
    @AppStorage("karaokeEnabled") private var karaokeEnabled = false
    @AppStorage("karaokeVocalLevel") private var karaokeVocalLevel = 0.0
    @AppStorage("kineticStyle") private var kineticStyle = KineticStyleChoice.auto.rawValue
    @AppStorage("kineticMotionLevel") private var kineticMotionLevel = "calm"
    @AppStorage("audioQuality") private var audioQuality = AudioQuality.high.rawValue
    @AppStorage("glassStyle") private var glassStyle = GlassStyle.off.rawValue
    @AppStorage("themeMode") private var themeMode = ThemeMode.dark.rawValue
    @AppStorage("syncThemeWithArtwork") private var syncThemeWithArtwork = true
    @AppStorage("themeLightPreset") private var themeLightPreset = "PRISM"
    @AppStorage("backdropStyle") private var backdropStyle = BackdropStyle.artwork.rawValue
    @AppStorage("reduceMotion") private var reduceMotion = false
    @AppStorage("showHomeHistory") private var showHomeHistory = true
    @AppStorage("autoplayEnabled") private var autoplayEnabled = true
    @AppStorage("incognitoMode") private var incognitoMode = false
    @AppStorage("lyricsOffsetMs") private var lyricsOffsetMs = 0.0
    @AppStorage("accentColorName") private var accentColorName = "Purple"
    @AppStorage("contentLanguage") private var contentLanguage = "en"
    @AppStorage("regionCode") private var regionCode = "US"
    @AppStorage("navigationPosition") private var navigationPosition = "side"
    @AppStorage("widgetShape") private var widgetShape = PrismWidgetShape.rounded.rawValue
    @AppStorage("widgetLayout") private var widgetLayout = PrismWidgetLayout.full.rawValue

    @State private var cookieInput = ""
    @State private var accountMessage: String?
    @State private var showWebSignIn = false
    @State private var showImmersive = false
    @State private var showCookieFallback = false
    @State private var confirmAction: LibraryResetAction?

    private enum LibraryResetAction: String, Identifiable {
        case history
        case likes
        case playlists

        var id: String { rawValue }

        var title: String {
            switch self {
            case .history: return "Clear play history?"
            case .likes: return "Remove all liked songs?"
            case .playlists: return "Delete all local playlists?"
            }
        }

        var message: String {
            switch self {
            case .history: return "Your recently played list and Replay play counts on this iPad will be cleared."
            case .likes: return "Clears the liked songs saved on this iPad. YouTube Music likes are not changed and will sync back when signed in."
            case .playlists: return "Removes the local playlist entries on this iPad. Copies already synced to YouTube Music stay in your account."
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                accountCard
                appearanceCard
                playbackCard
                widgetCard
                lyricsCard
                languageRegionCard
                libraryDataCard
                aboutCard
            }
            .padding(20)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Settings")
        .onChange(of: lyricsEnabled) { _, enabled in
            model.player.setLyricsEnabled(enabled)
        }
        .onChange(of: romanizeLyrics) { _, enabled in
            model.player.setRomanizeLyrics(enabled)
        }
        .onChange(of: karaokeEnabled) { _, enabled in
            model.player.setKaraokeEnabled(enabled)
        }
        .onChange(of: karaokeVocalLevel) { _, level in
            model.player.setKaraokeVocalLevel(level)
        }
        .onChange(of: incognitoMode) { _, enabled in
            model.setIncognitoMode(enabled)
        }
        .onChange(of: widgetShape) { _, _ in
            model.syncWidget()
        }
        .onChange(of: widgetLayout) { _, _ in
            model.syncWidget()
        }
        .sheet(isPresented: $showWebSignIn) {
            WebSignInSheet()
        }
        .fullScreenCover(isPresented: $showImmersive) {
            ImmersiveView()
        }
        .confirmationDialog(
            confirmAction?.title ?? "",
            isPresented: Binding(
                get: { confirmAction != nil },
                set: { if !$0 { confirmAction = nil } }
            ),
            titleVisibility: .visible,
            presenting: confirmAction
        ) { action in
            Button("Confirm", role: .destructive) {
                perform(action)
                confirmAction = nil
            }
            Button("Cancel", role: .cancel) { confirmAction = nil }
        } message: { action in
            Text(action.message)
        }
    }

    // MARK: - Cards

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title3.weight(.semibold))
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: 20)
    }

    private var accountCard: some View {
        card("Account") {
            if model.isSignedIn {
                HStack(spacing: 12) {
                    if let url = model.account?.avatarURL {
                        ArtworkView(url: url, size: 48, cornerRadius: 24)
                    } else {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 42))
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.account?.name ?? "Signed in to YouTube Music")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(model.account?.email ?? "YouTube Music account")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                HStack(spacing: 12) {
                    Button {
                        accountMessage = nil
                        Task { await model.syncLibrary() }
                    } label: {
                        if model.isSyncingLibrary {
                            HStack(spacing: 6) {
                                ProgressView()
                                Text("Syncing…")
                            }
                        } else {
                            Label("Sync Library Now", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .glassButtonStyle()
                    .disabled(model.isSyncingLibrary)
                    Button("Sign out", role: .destructive) {
                        model.signOut()
                        accountMessage = nil
                    }
                    .glassButtonStyle()
                }
                if let error = model.librarySyncError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if let last = model.lastLibrarySync {
                    Text("Last synced \(last.formatted(date: .abbreviated, time: .shortened)) · liked songs, playlists, albums and artists stay in sync with YouTube Music.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.secondary)
                        .frame(width: 8, height: 8)
                    Text("Signed out")
                        .font(.subheadline.weight(.medium))
                }
                Button {
                    accountMessage = nil
                    showWebSignIn = true
                } label: {
                    Label("Sign in with Google", systemImage: "person.crop.circle.badge.checkmark")
                        .frame(maxWidth: .infinity)
                }
                .glassButtonStyle(prominent: true)
            }
            Text("Signs in on Google's own page and loads your YouTube Music library. Liked songs, playlists, albums and artists sync both ways. Your password goes to Google; only the session cookies are kept, in this iPad's Keychain.")
                .font(.caption)
                .foregroundStyle(.secondary)
            DisclosureGroup("Advanced: paste a Cookie header", isExpanded: $showCookieFallback) {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Paste Cookie header", text: $cookieInput, axis: .vertical)
                        .lineLimit(2...5)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.caption.monospaced())
                        .padding(10)
                        .background(
                            Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    HStack(spacing: 12) {
                        Button("Sign in") {
                            if model.signIn(cookie: cookieInput) {
                                cookieInput = ""
                                accountMessage = "Signed in."
                            } else {
                                accountMessage = "Paste a non-empty Cookie header first."
                            }
                        }
                        .glassButtonStyle()
                        .disabled(cookieInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if let accountMessage {
                            Text(accountMessage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.top, 8)
            }
            .font(.subheadline)
        }
    }

    private var appearanceCard: some View {
        card("Appearance") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Menu position")
                    .font(.subheadline)
                Picker("Menu position", selection: $navigationPosition) {
                    Text("Side").tag("side")
                    Text("Top").tag("top")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Theme")
                    .font(.subheadline)
                Picker("Theme", selection: $themeMode) {
                    ForEach(ThemeMode.allCases) { mode in
                        Text(mode.label).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Glass")
                    .font(.subheadline)
                Picker("Glass", selection: $glassStyle) {
                    ForEach(GlassStyle.allCases) { style in
                        Text(style.label).tag(style.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Toggle("Sync theme with album art", isOn: $syncThemeWithArtwork)
            Text(syncThemeWithArtwork
                ? "Accent, controls and background follow the current song's cover colors."
                : "Using the selected color light / accent instead of the cover.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                Text("Color light")
                    .font(.subheadline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(SpectrumPreset.allCases) { preset in
                            Button {
                                themeLightPreset = preset.rawValue
                            } label: {
                                VStack(spacing: 4) {
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: preset.colors.map(\.color),
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(width: 54, height: 22)
                                        .overlay(
                                            Capsule().strokeBorder(
                                                Color.primary.opacity(themeLightPreset == preset.rawValue ? 0.9 : 0.12),
                                                lineWidth: themeLightPreset == preset.rawValue ? 2 : 1
                                            )
                                        )
                                    Text(preset.title)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .opacity(syncThemeWithArtwork ? 0.55 : 1)
                            .accessibilityLabel(preset.title)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("Accent color")
                        .font(.subheadline)
                    if syncThemeWithArtwork {
                        Text("· overridden by cover")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 14) {
                    ForEach(AccentPalette.options) { option in
                        Button {
                            accentColorName = option.name
                            if SpectrumPreset(rawValue: themeLightPreset) != nil || themeLightPreset.isEmpty {
                                themeLightPreset = "CUSTOM"
                            }
                        } label: {
                            Circle()
                                .fill(option.color)
                                .frame(width: 28, height: 28)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            Color.primary.opacity(
                                                themeLightPreset == "CUSTOM" && accentColorName == option.name ? 0.9 : 0
                                            ),
                                            lineWidth: 2
                                        )
                                        .padding(-4)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(option.name)
                    }
                }
                Text("Pick a light preset for Prism's spectrum colors, or an accent circle for a custom single accent.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Background")
                    .font(.subheadline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(BackdropStyle.allCases) { style in
                            Button {
                                backdropStyle = style.rawValue
                            } label: {
                                VStack(spacing: 4) {
                                    Circle()
                                        .fill(
                                            LinearGradient(
                                                colors: previewColors(for: style),
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 40, height: 40)
                                        .overlay(
                                            Circle().strokeBorder(
                                                Color.primary.opacity(backdropStyle == style.rawValue ? 0.9 : 0.12),
                                                lineWidth: backdropStyle == style.rawValue ? 2 : 1
                                            )
                                        )
                                    Text(style.title)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 58)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(style.title)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            Toggle("Reduce motion", isOn: $reduceMotion)
            Text("Theme: System, Light, Dark or Black (pure black). Glass: Off (solid cards), Frosted Glass or Liquid Glass (Regular / Clear) on iPadOS 26. Sync theme with album art colors the app (accent, controls, player, background) from the current cover; otherwise Color light / Accent color are used. Background: Album Art ambient blur, Classic, or Prism's drifting color fields and blends.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func previewColors(for style: BackdropStyle) -> [Color] {
        let dark = ThemeResolver.isDark(themeMode: themeMode, system: colorScheme)
        let colors = style.colors(dark: dark)
        if colors.isEmpty {
            return [
                RGBColor(hex: 0x7C5CFF).color,
                RGBColor(hex: 0xE86FA6).color,
                dark ? RGBColor(hex: 0x15131E).color : RGBColor(hex: 0xF3EEF9).color
            ]
        }
        return colors.map(\.color)
    }

    private var playbackCard: some View {
        card("Playback") {
            Toggle("Incognito mode", isOn: $incognitoMode)
            Text("Stops recording plays in Recently Played and Replay and saves no search history (your existing history is kept), clears the saved last song and keeps the widget idle, and makes Autoplay use YouTube Music's radio for the current song without your listening profile. Likes and playlists are unchanged. You can also toggle it from the player's \u{22EF} menu.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text("Audio quality")
                    .font(.subheadline)
                Picker("Audio quality", selection: $audioQuality) {
                    Text("High").tag(AudioQuality.high.rawValue)
                    Text("Normal").tag(AudioQuality.normal.rawValue)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                SystemVolumeSlider()
                    .frame(height: 32)
                Image(systemName: "speaker.wave.3.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Player style")
                    .font(.subheadline)
                Picker("Player style", selection: $playerSkin) {
                    ForEach(PlayerSkin.allCases) { skin in
                        Text(skin.title).tag(skin.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Progress bar")
                    .font(.subheadline)
                Picker("Progress bar", selection: $progressBarStyle) {
                    ForEach(PrismProgressStyle.allCases) { style in
                        Text(style.title).tag(style.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Karaoke (lower vocals)", isOn: $karaokeEnabled)
                if karaokeEnabled {
                    HStack {
                        Text("Vocal level")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((karaokeVocalLevel * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $karaokeVocalLevel, in: 0...1, step: 0.05)
                }
                if let status = model.player.karaokeStemStatus {
                    Text(status)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text("Uses Prism's two-stage Sing vocal separation: a quick spectral vocal stem becomes active in seconds, then the full Spleeter ML stem replaces it for cleaner vocal removal. The song plays normally until the first stem is aligned. 0% removes the lead vocal; higher values leave more of the original vocal.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Immersive kinetic lyrics")
                    .font(.subheadline)
                Picker("Immersive kinetic lyrics", selection: $kineticStyle) {
                    ForEach(KineticStyleChoice.allCases) { choice in
                        Text(choice.title).tag(choice.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Kinetic motion")
                    .font(.subheadline)
                Picker("Kinetic motion", selection: $kineticMotionLevel) {
                    Text("Calm").tag("calm")
                    Text("Lively").tag("lively")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Button {
                showImmersive = true
            } label: {
                Label("Open Immersive Mode", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .glassButtonStyle()
            Toggle("Show recently played on Home", isOn: $showHomeHistory)
            Toggle("Autoplay radio when the queue ends", isOn: $autoplayEnabled)
            Text("High picks the best audio/mp4 stream (about 128 kbps); Normal picks the smaller one. Volume uses the iPad's system volume, so it matches the hardware buttons and Control Center. Autoplay adds similar songs from YouTube Music radio when the queue runs out. Progress bar chooses the player's scrubber look: Hairline, Bold, Thumb, Wave (an animated waveform) or Ribbons (flowing strands over the played part). Immersive mode opens from the expand button in the player (or the button above): a clock stage, big lyrics, kinetic word-by-word lyrics and an artwork view in your player style. Kinetic lyrics can follow the song's mood automatically or use Edit, Lens, Dust, Typewriter, Fade or Cascade; Calm and Lively scale the camera motion, and Reduce Motion turns it off.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var widgetCard: some View {
        card("Widget") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Layout")
                    .font(.subheadline)
                Picker("Widget layout", selection: $widgetLayout) {
                    ForEach(PrismWidgetLayout.allCases) { layout in
                        Text(layout.title).tag(layout.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Artwork & control shape")
                    .font(.subheadline)
                Picker("Widget shape", selection: $widgetShape) {
                    ForEach(PrismWidgetShape.allCases) { shape in
                        Text(shape.title).tag(shape.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Text("Full shows the cover, title, progress with times and controls. Compact keeps larger controls with less text. Artwork uses the cover as a full-bleed background. Shapes apply to the cover art and control buttons. On iPad, add the extra-large widget for the biggest layout. The separate Vinyl widget spins a record with your cover, tonearm and controls while music plays. The Cassette widget shows your song on a cassette tape with a printed cover label, turning reels, progress and controls.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var lyricsCard: some View {
        card("Lyrics") {
            Toggle("Synced lyrics", isOn: $lyricsEnabled)
            Toggle("Romanize lyrics", isOn: $romanizeLyrics)
            Text("Romanize shows English-alphabet readings under lyrics in other scripts (Hindi, Japanese, Korean, Chinese, Arabic, Cyrillic and more). The player also shows a Romanize button while a song's lyrics need it.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lyrics offset")
                        .font(.subheadline)
                    Text("Positive values show each line later; negative values show it earlier.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Stepper(value: $lyricsOffsetMs, in: -3000...3000, step: 250) {
                    Text(String(format: "%+.2f s", lyricsOffsetMs / 1000.0))
                        .font(.subheadline.monospacedDigit())
                        .frame(minWidth: 64, alignment: .trailing)
                }
            }
            if lyricsOffsetMs != 0 {
                Button("Reset offset") { lyricsOffsetMs = 0 }
                    .font(.caption.weight(.semibold))
            }
            Text("Fetches lyrics from a ranked chain of sources: Better Lyrics, Unison, BiniLyrics, Better Lyrics Portato, Musixmatch, lrc.red, LRCLib and Better Lyrics Legato. Use “Lyrics Sync” in the player's ⋯ menu or the offset above to fine-tune timing, or “Search Lyrics” to pick a different match.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var languageRegionCard: some View {
        card("Language & region") {
            Picker("Content language", selection: $contentLanguage) {
                ForEach(SettingsCatalog.languages) { option in
                    Text(option.name).tag(option.code)
                }
            }
            Picker("Country", selection: $regionCode) {
                ForEach(SettingsCatalog.regions) { option in
                    Text(option.name).tag(option.code)
                }
            }
            Text("Used for search, home and recommendations. Changes apply to new requests right away.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var libraryDataCard: some View {
        card("Library & data") {
            let snapshot = librarySnapshot
            Text("\(snapshot.likedTracks.count) liked songs · \(snapshot.playlists.count) local playlists · \(snapshot.history.count) recent plays")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(role: .destructive) {
                confirmAction = .history
            } label: {
                Label("Clear play history", systemImage: "clock.arrow.circlepath")
            }
            .disabled(snapshot.history.isEmpty)
            Button(role: .destructive) {
                confirmAction = .likes
            } label: {
                Label("Remove all liked songs", systemImage: "heart.slash")
            }
            .disabled(snapshot.likedTracks.isEmpty)
            Button(role: .destructive) {
                confirmAction = .playlists
            } label: {
                Label("Delete all local playlists", systemImage: "trash")
            }
            .disabled(snapshot.playlists.isEmpty)
            if let backup = backupJSON {
                ShareLink(item: backup) {
                    Label("Export library backup (.json)", systemImage: "square.and.arrow.up")
                }
            }
            Text("Backups contain liked songs, local playlists and history as JSON text; keep them somewhere safe.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var aboutCard: some View {
        card("About") {
            Text("Prism for iPad \(Self.version)")
                .font(.subheadline.weight(.medium))
            Text("GPL-3.0-or-later · based on Prism by Yigder")
                .font(.caption)
                .foregroundStyle(.secondary)
            Link("Prism on GitHub", destination: URL(string: "https://github.com/Yigder/Prism")!)
                .font(.caption.weight(.medium))
            Link(
                "Prism for iPad nightlies",
                destination: URL(string: "https://github.com/adithya-s-119/prism-ipad/releases/tag/nightly")!
            )
            .font(.caption.weight(.medium))
            Text("Not affiliated with Google, YouTube or YouTube Music.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: - Actions and computed data

    private var librarySnapshot: LibrarySnapshot {
        _ = model.libraryRevision
        return model.library.snapshot
    }

    private var backupJSON: String? {
        let snapshot = librarySnapshot
        guard !snapshot.likedTracks.isEmpty || !snapshot.playlists.isEmpty || !snapshot.history.isEmpty else {
            return nil
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func perform(_ action: LibraryResetAction) {
        switch action {
        case .history:
            model.clearHistory()
        case .likes:
            model.clearLikes()
        case .playlists:
            model.clearPlaylists()
        }
    }

    private static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }
}
