import AppIntents
import Foundation

/// Shared between the Prism app and the PrismWidget extension. Both targets compile this file.
enum PrismWidgetConfig {
    static let defaultAppGroup = "group.com.prism.music.ios"
    static let appGroupInfoKey = "PrismWidgetAppGroupIdentifier"
    static let snapshotKey = "PrismWidgetSnapshot"
    static let artworkDirectoryName = "Widgets"
    static let artworkFileName = "now-playing-art.jpg"
}

/// Selectable artwork/control shapes for the Now Playing widget.
enum PrismWidgetShape: String, CaseIterable, Identifiable, Sendable {
    case rounded
    case circle
    case square
    case pill

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rounded: return "Rounded"
        case .circle: return "Circle"
        case .square: return "Square"
        case .pill: return "Pill"
        }
    }
}

/// Selectable widget layouts: full info, controls-first compact, or artwork-first.
enum PrismWidgetLayout: String, CaseIterable, Identifiable, Sendable {
    case full
    case compact
    case artwork

    var id: String { rawValue }

    var title: String {
        switch self {
        case .full: return "Full"
        case .compact: return "Compact"
        case .artwork: return "Artwork"
        }
    }
}

/// A snapshot of the current playback state, stored as JSON in the shared App Group defaults.
struct PrismNowPlayingSnapshot: Codable, Equatable, Sendable {
    let trackId: String?
    let title: String
    let artist: String
    let album: String?
    let isPlaying: Bool
    /// Seconds into the track at `updatedAt`.
    let position: Double
    let duration: Double
    /// Unix timestamp (seconds) when this snapshot was written.
    let updatedAt: TimeInterval
    let canGoPrevious: Bool
    let canGoNext: Bool
    let isLiked: Bool
    /// File name inside `<app group>/Widgets/` holding the cover JPEG.
    let artworkFile: String?
    let palettePrimaryARGB: UInt32?
    let paletteSecondaryARGB: UInt32?
    let paletteAverageARGB: UInt32?
    /// Widget appearance preferences mirrored from the app settings.
    let widgetShape: String?
    let widgetLayout: String?

    init(
        trackId: String?,
        title: String,
        artist: String,
        album: String? = nil,
        isPlaying: Bool,
        position: Double,
        duration: Double,
        updatedAt: TimeInterval,
        canGoPrevious: Bool = true,
        canGoNext: Bool = true,
        isLiked: Bool = false,
        artworkFile: String? = nil,
        palettePrimaryARGB: UInt32? = nil,
        paletteSecondaryARGB: UInt32? = nil,
        paletteAverageARGB: UInt32? = nil,
        widgetShape: String? = nil,
        widgetLayout: String? = nil
    ) {
        self.trackId = trackId
        self.title = title
        self.artist = artist
        self.album = album
        self.isPlaying = isPlaying
        self.position = position
        self.duration = duration
        self.updatedAt = updatedAt
        self.canGoPrevious = canGoPrevious
        self.canGoNext = canGoNext
        self.isLiked = isLiked
        self.artworkFile = artworkFile
        self.palettePrimaryARGB = palettePrimaryARGB
        self.paletteSecondaryARGB = paletteSecondaryARGB
        self.paletteAverageARGB = paletteAverageARGB
        self.widgetShape = widgetShape
        self.widgetLayout = widgetLayout
    }

    var resolvedWidgetShape: PrismWidgetShape {
        PrismWidgetShape(rawValue: widgetShape ?? "") ?? .rounded
    }

    var resolvedWidgetLayout: PrismWidgetLayout {
        PrismWidgetLayout(rawValue: widgetLayout ?? "") ?? .full
    }

    var hasTrack: Bool {
        guard let trackId else { return false }
        return !trackId.isEmpty
    }

    /// Seconds into the track, clamped to the known duration.
    var clampedPosition: Double {
        guard duration > 0 else { return max(0, position) }
        return min(max(0, position), duration)
    }

    /// Wall-clock span of the track while it is playing; nil when paused or already past its end.
    var playingInterval: ClosedRange<Date>? {
        guard isPlaying, duration > 0 else { return nil }
        let start = Date(timeIntervalSince1970: updatedAt - clampedPosition)
        let end = start.addingTimeInterval(duration)
        return end > Date() ? start...end : nil
    }

    /// False when a stored "playing" snapshot is stale (its projected end has passed).
    var showsPlaying: Bool {
        isPlaying && !(duration > 0 && playingInterval == nil)
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(clampedPosition / duration, 0), 1)
    }
}

/// Resolves the shared App Group. AltStore/SideStore can register the group under the signing
/// team as `<configured>.<TEAMID>`; the embedded provisioning profile names the actual group.
enum PrismWidgetGroup {
    static let identifier: String? = resolveIdentifier()

    static var defaults: UserDefaults? {
        identifier.flatMap { UserDefaults(suiteName: $0) }
    }

    static var containerURL: URL? {
        identifier.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
    }

    private static func resolveIdentifier() -> String? {
        let configured = (Bundle.main.object(forInfoDictionaryKey: PrismWidgetConfig.appGroupInfoKey) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = (configured?.isEmpty == false ? configured! : PrismWidgetConfig.defaultAppGroup)
        let provisioned = provisionedAppGroups()
        let candidates = provisioned.filter { $0.lowercased().hasPrefix(base.lowercased()) } + [base] + provisioned
        return candidates.first {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        } ?? candidates.first
    }

    private static func provisionedAppGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data[start.lowerBound..<end.upperBound],
                  format: nil
              ) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else {
            return []
        }
        return groups
    }
}

enum PrismWidgetStore {
    static func readSnapshot() -> PrismNowPlayingSnapshot? {
        guard let data = PrismWidgetGroup.defaults?.data(forKey: PrismWidgetConfig.snapshotKey) else {
            return nil
        }
        return try? JSONDecoder().decode(PrismNowPlayingSnapshot.self, from: data)
    }

    @discardableResult
    static func write(snapshot: PrismNowPlayingSnapshot) -> Bool {
        guard let defaults = PrismWidgetGroup.defaults,
              let data = try? JSONEncoder().encode(snapshot) else {
            return false
        }
        defaults.set(data, forKey: PrismWidgetConfig.snapshotKey)
        return true
    }

    static func artworkURL(fileName: String?) -> URL? {
        guard let fileName, !fileName.isEmpty, let container = PrismWidgetGroup.containerURL else {
            return nil
        }
        return container
            .appendingPathComponent(PrismWidgetConfig.artworkDirectoryName, isDirectory: true)
            .appendingPathComponent(fileName)
    }

    @discardableResult
    static func writeArtwork(data: Data, fileName: String) -> Bool {
        guard let container = PrismWidgetGroup.containerURL else { return false }
        let directory = container.appendingPathComponent(PrismWidgetConfig.artworkDirectoryName, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(fileName)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

/// Playback controls for widgets. `AudioPlaybackIntent` makes iOS run this intent in the app
/// process, where `handler` is set at launch and drives the real AVPlayer. Included in both the
/// app and widget targets.
@available(iOS 17.0, *)
struct PrismPlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Prism Playback"
    static let isDiscoverable = false
    @MainActor static var handler: ((String) -> Void)?

    @Parameter(title: "command")
    var command: String

    init(command: String) {
        self.command = command
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        Self.handler?(command)
        return .result()
    }
}
