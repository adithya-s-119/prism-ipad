import SwiftUI
import PrismKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("lyricsEnabled") private var lyricsEnabled = true
    @AppStorage("audioQuality") private var audioQuality = AudioQuality.high.rawValue
    @AppStorage("liquidGlassEnabled") private var liquidGlassEnabled = false
    @State private var cookieInput = ""
    @State private var accountMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                accountCard
                appearanceCard
                playbackCard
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
    }

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Account")
                .font(.title3.weight(.semibold))
            HStack(spacing: 8) {
                Circle()
                    .fill(model.isSignedIn ? Color.green : Color.secondary)
                    .frame(width: 8, height: 8)
                Text(model.isSignedIn ? "Signed in" : "Signed out")
                    .font(.subheadline.weight(.medium))
            }
            if model.isSignedIn {
                Button("Sign out", role: .destructive) {
                    model.signOut()
                    accountMessage = nil
                }
                .glassButtonStyle()
            }
            Text("Paste the Cookie header from music.youtube.com (browser developer tools → Network → request headers) to bring in your YouTube Music library. It is stored only in this iPad's Keychain.")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("Paste Cookie header", text: $cookieInput, axis: .vertical)
                .lineLimit(2...5)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.caption.monospaced())
                .padding(10)
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack(spacing: 12) {
                Button("Sign in") {
                    if model.signIn(cookie: cookieInput) {
                        cookieInput = ""
                        accountMessage = "Signed in."
                    } else {
                        accountMessage = "Paste a non-empty Cookie header first."
                    }
                }
                .glassButtonStyle(prominent: true)
                .disabled(cookieInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let accountMessage {
                    Text(accountMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: 20)
    }

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Appearance")
                .font(.title3.weight(.semibold))
            Toggle("Liquid Glass", isOn: $liquidGlassEnabled)
            Text("On: Liquid Glass materials on iPadOS 26+ for the mini player, controls and panels. Off: classic Prism-style solid dark cards.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: 20)
    }

    private var playbackCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Playback")
                .font(.title3.weight(.semibold))
            Toggle("Synced lyrics", isOn: $lyricsEnabled)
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
            Text("High picks the best audio/mp4 stream (about 128 kbps); Normal picks the smaller one. Takes effect on the next song.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: 20)
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("About")
                .font(.title3.weight(.semibold))
            Text("Prism for iPad \(Self.version)")
                .font(.subheadline.weight(.medium))
            Text("GPL-3.0-or-later · based on Prism by Yigder")
                .font(.caption)
                .foregroundStyle(.secondary)
            Link("Prism on GitHub", destination: URL(string: "https://github.com/Yigder/Prism")!)
                .font(.caption.weight(.medium))
            Text("Not affiliated with Google, YouTube or YouTube Music.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: 20)
    }

    private static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }
}
