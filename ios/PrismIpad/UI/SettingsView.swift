import SwiftUI
import PrismKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("lyricsEnabled") private var lyricsEnabled = true
    @AppStorage("audioQuality") private var audioQuality = AudioQuality.high.rawValue
    @AppStorage("liquidGlassEnabled") private var liquidGlassEnabled = false
    @AppStorage("themeMode") private var themeMode = ThemeMode.dark.rawValue
    @AppStorage("showHomeHistory") private var showHomeHistory = true
    @AppStorage("contentLanguage") private var contentLanguage = "en"
    @AppStorage("regionCode") private var regionCode = "US"

    @State private var cookieInput = ""
    @State private var accountMessage: String?
    @State private var showWebSignIn = false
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
            case .history: return "Your recently played list on this iPad will be emptied."
            case .likes: return "Liked songs saved on this iPad will be removed."
            case .playlists: return "Every playlist saved on this iPad will be deleted."
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                accountCard
                appearanceCard
                playbackCard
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
        .sheet(isPresented: $showWebSignIn) {
            WebSignInSheet()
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
            HStack(spacing: 8) {
                Circle()
                    .fill(model.isSignedIn ? Color.green : Color.secondary)
                    .frame(width: 8, height: 8)
                Text(model.isSignedIn ? "Signed in to YouTube Music" : "Signed out")
                    .font(.subheadline.weight(.medium))
            }
            if model.isSignedIn {
                Button("Sign out", role: .destructive) {
                    model.signOut()
                    accountMessage = nil
                }
                .glassButtonStyle()
            } else {
                Button {
                    accountMessage = nil
                    showWebSignIn = true
                } label: {
                    Label("Sign in with Google", systemImage: "person.crop.circle.badge.checkmark")
                        .frame(maxWidth: .infinity)
                }
                .glassButtonStyle(prominent: true)
            }
            Text("Signs in on Google's own page and loads your YouTube Music playlists and liked music. Your password goes to Google; only the session cookies are kept, in this iPad's Keychain.")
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
            Toggle("Liquid Glass", isOn: $liquidGlassEnabled)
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
            Text("Liquid Glass uses iPadOS 26 glass materials for the mini player, controls and panels. Theme changes the app's colors.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var playbackCard: some View {
        card("Playback") {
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
                Image(systemName: "speaker.wave.2.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(
                        get: { model.player.volume },
                        set: { model.player.setVolume($0) }
                    ),
                    in: 0...1
                )
                .accessibilityLabel("Volume")
            }
            Toggle("Show recently played on Home", isOn: $showHomeHistory)
            Text("High picks the best audio/mp4 stream (about 128 kbps); Normal picks the smaller one. Volume applies to Prism's playback and is remembered.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var lyricsCard: some View {
        card("Lyrics") {
            Toggle("Synced lyrics", isOn: $lyricsEnabled)
            Text("Fetches time-synced lyrics from LRCLIB for the current track. Use “Search lyrics” in the player to pick a different match.")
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
