import Combine
import Foundation
import QuartzCore
import SwiftUI
import PrismKit

/// Word/syllable-synced karaoke lyrics: the active line fills word by word on a 60 fps clock
/// (isolated to just that line so the rest of the list, background and controls never re-layout
/// per frame), the active line stays centered, other lines are dimmed, and tapping a line seeks.
struct KaraokeLyricsView: View {
    let lyrics: Lyrics
    /// Optional Latin-letter romanization per synced line (nil entries are already Latin or
    /// couldn't be romanized). Shown as a smaller line under the original when provided.
    var romanized: [String?]? = nil
    var maxFontSize: CGFloat = 38

    @Environment(AppModel.self) private var model
    @AppStorage("lyricsOffsetMs") private var lyricsOffsetMs = 0.0
    @State private var activeIndex: Int?
    @State private var userScrolledRecently = false
    @State private var lineClock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var groups: [KaraokeLineGroup] {
        Self.groupLines(lyrics.synced, romanized: romanized)
    }

    private static func groupLines(_ lines: [LyricLine], romanized: [String?]? = nil) -> [KaraokeLineGroup] {
        var mainIndices = lines.indices.filter { !lines[$0].isBackground }
        if mainIndices.isEmpty {
            mainIndices = Array(lines.indices)
        }
        var result = mainIndices.map { index in
            let roman: String? = {
                guard let romanized, romanized.indices.contains(index) else { return nil }
                return romanized[index]
            }()
            return KaraokeLineGroup(id: index, mainIndex: index, main: lines[index], romanized: roman, backgrounds: [])
        }
        let backgroundIndices = lines.indices.filter { lines[$0].isBackground }
        for backgroundIndex in backgroundIndices {
            let background = lines[backgroundIndex]
            var target: Int?
            for (groupIndex, group) in result.enumerated() {
                let main = group.main
                if main.time <= background.time + 0.25 {
                    if let mainEnd = main.endTime {
                        if background.time <= mainEnd + 0.75 {
                            target = groupIndex
                        }
                    } else {
                        target = groupIndex
                    }
                }
            }
            let destination = target ?? (result.isEmpty ? nil : 0)
            if let destination {
                result[destination].backgrounds.append(
                    KaraokeBackgroundLine(id: backgroundIndex, line: background)
                )
            }
        }
        for index in result.indices {
            result[index].backgrounds.sort { $0.line.time < $1.line.time }
        }
        return result
    }

    var body: some View {
        GeometryReader { proxy in
            content(size: proxy.size)
        }
        .onAppear {
            refreshActiveIndex()
        }
        .onReceive(lineClock) { _ in
            if model.player.isPlaying {
                refreshActiveIndex()
            }
        }
        .onChange(of: model.player.currentTime) { _, _ in
            if !model.player.isPlaying {
                refreshActiveIndex()
            }
        }
        .onChange(of: lyricsOffsetMs) { _, _ in
            refreshActiveIndex()
        }
        .onChange(of: model.player.isPlaying) { _, _ in
            refreshActiveIndex()
        }
    }

    private func refreshActiveIndex() {
        let time = model.player.livePosition - lyricsOffsetMs / 1000.0
        let next = Self.activeLineIndex(in: lyrics.synced, time: time)
        if next != activeIndex {
            activeIndex = next
        }
    }

    private func content(size: CGSize) -> some View {
        let fontSize = min(max(size.width * 0.06, 22), maxFontSize)
        let verticalInset = max(size.height * 0.40, 70)
        let lineGroups = groups
        return ScrollViewReader { proxy in
            ZStack(alignment: .top) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: max(fontSize * 0.82, 18)) {
                        ForEach(lineGroups) { group in
                            VStack(spacing: 4) {
                                Group {
                                    if group.mainIndex == activeIndex {
                                        ActiveKaraokeLineView(line: group.main, fontSize: fontSize)
                                    } else {
                                        StaticKaraokeLineView(
                                            line: group.main,
                                            hasPassed: activeIndex.map { group.mainIndex < $0 } ?? false,
                                            fontSize: fontSize
                                        )
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    model.player.seek(to: max(0, group.main.time + lyricsOffsetMs / 1000.0))
                                }

                                if let roman = group.romanized, !roman.isEmpty {
                                    Text(roman)
                                        .font(.system(
                                            size: max(fontSize * 0.60, 13),
                                            weight: group.mainIndex == activeIndex ? .semibold : .medium
                                        ))
                                        .foregroundStyle(Color.primary.opacity(group.mainIndex == activeIndex ? 0.84 : 0.40))
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .onTapGesture {
                                            model.player.seek(to: max(0, group.main.time + lyricsOffsetMs / 1000.0))
                                        }
                                        .transition(.opacity)
                                }

                                if !group.backgrounds.isEmpty {
                                    VStack(spacing: 2) {
                                        ForEach(group.backgrounds) { background in
                                            BackgroundKaraokeLineView(
                                                line: background.line,
                                                fontSize: max(fontSize * 0.72, 15)
                                            )
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                model.player.seek(to: max(0, background.line.time + lyricsOffsetMs / 1000.0))
                                            }
                                        }
                                    }
                                }
                            }
                            .id(group.id)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, verticalInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(.easeInOut(duration: 0.25), value: romanized != nil)
                }
                .onAppear {
                    if let activeIndex {
                        proxy.scrollTo(activeIndex, anchor: .center)
                    }
                }
                .onChange(of: activeIndex) { _, newValue in
                    guard let newValue, !userScrolledRecently else { return }
                    withAnimation(.easeInOut(duration: 0.45)) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { _ in
                            if !userScrolledRecently {
                                userScrolledRecently = true
                            }
                        }
                )

                if userScrolledRecently {
                    Button {
                        userScrolledRecently = false
                        if let activeIndex {
                            withAnimation(.easeInOut(duration: 0.45)) {
                                proxy.scrollTo(activeIndex, anchor: .center)
                            }
                        }
                    } label: {
                        Label("Resume Autoscroll", systemImage: "arrow.down")
                            .font(.caption.weight(.semibold))
                    }
                    .glassButtonStyle()
                    .padding(.top, 4)
                    .transition(.opacity)
                }
            }
        }
    }

    static func activeLineIndex(in lines: [LyricLine], time: TimeInterval) -> Int? {
        var result: Int?
        for (index, line) in lines.enumerated() where !line.isBackground {
            if line.time <= time + 0.15 {
                result = index
            } else {
                break
            }
        }
        return result
    }
}

private struct KaraokeLineGroup: Identifiable {
    let id: Int
    let mainIndex: Int
    let main: LyricLine
    let romanized: String?
    var backgrounds: [KaraokeBackgroundLine]
}

private struct KaraokeBackgroundLine: Identifiable {
    let id: Int
    let line: LyricLine
}

/// Overlapping background-vocal line shown beneath its main line, Spicy Lyrics style. It stays
/// dim until its time range, fills smoothly while sung, and never replaces the main active line.
private struct BackgroundKaraokeLineView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("lyricsOffsetMs") private var lyricsOffsetMs = 0.0
    let line: LyricLine
    let fontSize: CGFloat

    @State private var liveTime: TimeInterval = 0
    @State private var clock = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    private var adjustedTime: TimeInterval {
        liveTime - lyricsOffsetMs / 1000.0
    }

    private var isActive: Bool {
        let starts = line.time <= adjustedTime + 0.15
        let ends = line.endTime.map { adjustedTime <= $0 + 0.35 } ?? true
        return starts && ends
    }

    private var hasPassed: Bool {
        guard let end = line.endTime else { return false }
        return adjustedTime > end + 0.35
    }

    var body: some View {
        KaraokeLineContent(
            line: line,
            time: adjustedTime,
            isActive: isActive,
            hasPassed: hasPassed,
            fontSize: fontSize
        )
        .opacity(0.92)
        .onReceive(clock) { _ in
            if model.player.isPlaying {
                liveTime = model.player.livePosition
            }
        }
        .onAppear {
            liveTime = model.player.livePosition
        }
        .onChange(of: model.player.currentTime) { _, _ in
            if !model.player.isPlaying {
                liveTime = model.player.livePosition
            }
        }
        .onChange(of: model.player.isPlaying) { _, _ in
            liveTime = model.player.livePosition
        }
    }
}

/// The active line: a lightweight 60 fps timer updates only this view's fill progress.
private struct ActiveKaraokeLineView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("lyricsOffsetMs") private var lyricsOffsetMs = 0.0
    let line: LyricLine
    let fontSize: CGFloat

    @State private var liveTime: TimeInterval = 0
    @State private var hostAnchor: CFTimeInterval = CACurrentMediaTime()
    @State private var clock = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        KaraokeLineContent(
            line: line,
            time: liveTime - lyricsOffsetMs / 1000.0,
            isActive: true,
            hasPassed: false,
            fontSize: fontSize
        )
        .onReceive(clock) { _ in
            let now = CACurrentMediaTime()
            if model.player.isPlaying {
                // Advance on the smooth host clock between audio time samples, nudging
                // toward AVPlayer's time so the soft fill edge glides at display refresh
                // rate instead of stepping on audio-clock updates.
                let sampled = model.player.livePosition
                let predicted = liveTime + max(0, now - hostAnchor)
                let delta = sampled - predicted
                liveTime = abs(delta) > 0.25 ? sampled : predicted + delta * 0.08
            }
            hostAnchor = now
        }
        .onAppear {
            liveTime = model.player.livePosition
            hostAnchor = CACurrentMediaTime()
        }
        .onChange(of: model.player.currentTime) { _, _ in
            if !model.player.isPlaying {
                liveTime = model.player.livePosition
                hostAnchor = CACurrentMediaTime()
            }
        }
        .onChange(of: model.player.isPlaying) { _, _ in
            liveTime = model.player.livePosition
            hostAnchor = CACurrentMediaTime()
        }
    }
}

private struct StaticKaraokeLineView: View {
    let line: LyricLine
    let hasPassed: Bool
    let fontSize: CGFloat

    var body: some View {
        KaraokeLineContent(
            line: line,
            time: 0,
            isActive: false,
            hasPassed: hasPassed,
            fontSize: fontSize
        )
    }
}

/// A display word: adjacent syllable tokens with no whitespace between them (for example
/// lrc.red's "Every"+"thing") are kept in one group so they stay contiguous, wrap together and
/// lift/glow as one word while each syllable still fills on its own timing.
private struct KaraokeWord: Identifiable {
    let id: Int
    let parts: [LyricPart]

    var start: TimeInterval { parts.first?.time ?? 0 }
    var end: TimeInterval { parts.map(\.endTime).max() ?? start }

    static func group(_ parts: [LyricPart]) -> [KaraokeWord] {
        var words: [KaraokeWord] = []
        var current: [LyricPart] = []
        for part in parts {
            if let previous = current.last, !previous.text.hasSuffix(" ") {
                current.append(part)
            } else {
                if !current.isEmpty {
                    words.append(KaraokeWord(id: words.count, parts: current))
                }
                current = [part]
            }
        }
        if !current.isEmpty {
            words.append(KaraokeWord(id: words.count, parts: current))
        }
        return words
    }
}

private struct KaraokeLineContent: View {
    let line: LyricLine
    let time: TimeInterval
    let isActive: Bool
    let hasPassed: Bool
    let fontSize: CGFloat

    private var words: [KaraokeWord] {
        KaraokeWord.group(line.parts)
    }

    var body: some View {
        Group {
            if line.parts.isEmpty {
                Text(line.text)
                    .font(.system(size: fontSize, weight: isActive ? .bold : .semibold))
                    .foregroundStyle(Color.primary.opacity(isActive ? 1.0 : (hasPassed ? 0.22 : 0.34)))
                    .multilineTextAlignment(.leading)
                    .lineSpacing(fontSize * 0.18)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                FlowLayout(
                    horizontalSpacing: 0,
                    verticalSpacing: fontSize * 0.22,
                    fontSize: fontSize,
                    bold: isActive,
                    contentKey: "\(line.parts.count)|\(line.text)"
                ) {
                    ForEach(words) { word in
                        KaraokeWordView(
                            word: word,
                            time: time,
                            isActiveLine: isActive,
                            hasPassed: hasPassed,
                            fontSize: fontSize
                        )
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct KaraokeWordView: View {
    let word: KaraokeWord
    let time: TimeInterval
    let isActiveLine: Bool
    let hasPassed: Bool
    let fontSize: CGFloat

    private var progress: Double {
        guard isActiveLine else { return 0 }
        let duration = max(word.end - word.start, 0.06)
        let value = (time - word.start) / duration
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    /// 0 at the start and end of a word, peaking mid-word: drives the Spicy-style lift/glow.
    private var wave: Double {
        guard isActiveLine, progress > 0, progress < 1 else { return 0 }
        return sin(Double.pi * progress)
    }

    var body: some View {
        let lift = CGFloat(wave)
        HStack(spacing: 0) {
            ForEach(Array(word.parts.enumerated()), id: \.offset) { _, part in
                KaraokePartView(
                    part: part,
                    time: time,
                    isActiveLine: isActiveLine,
                    hasPassed: hasPassed,
                    fontSize: fontSize
                )
            }
        }
        .scaleEffect(1 + 0.045 * lift, anchor: .center)
        .offset(y: -fontSize * 0.055 * lift)
        .shadow(
            color: Color.primary.opacity(0.32 * wave),
            radius: fontSize * 0.14 * lift
        )
    }
}

private struct KaraokePartView: View {
    let part: LyricPart
    let time: TimeInterval
    let isActiveLine: Bool
    let hasPassed: Bool
    let fontSize: CGFloat

    private var displayText: String {
        part.text.replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    private var progress: Double {
        guard isActiveLine else { return 0 }
        let duration = max(part.endTime - part.time, 0.06)
        let value = (time - part.time) / duration
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    var body: some View {
        let font = Font.system(size: fontSize, weight: isActiveLine ? .bold : .semibold)
        if isActiveLine {
            Text(displayText)
                .font(font)
                .foregroundStyle(activeFill)
                .fixedSize(horizontal: true, vertical: false)
        } else {
            Text(displayText)
                .font(font)
                .foregroundStyle(Color.primary.opacity(hasPassed ? 0.22 : 0.34))
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    /// Spicy Lyrics-style karaoke fill: a soft 20%-wide edge sweeps across the word from -20%
    /// (fully unsung at word start) to 100% (fully sung at word end), with white on the sung
    /// side and translucent white on the unsung side. Edge positions are in fractions of the
    /// token's own width.
    private var activeFill: LinearGradient {
        let edgeWidth = 0.20
        let lit = 1.0
        let dim = 0.38
        let p = Double(min(max(progress, 0), 1))
        let edgeStart = -edgeWidth + (1.0 + edgeWidth) * p

        func alpha(at x: Double) -> Double {
            if x <= edgeStart { return lit }
            if x >= edgeStart + edgeWidth { return dim }
            let t = (x - edgeStart) / edgeWidth
            return lit + (dim - lit) * t
        }

        var stops: [Gradient.Stop] = []
        stops.append(.init(color: Color.primary.opacity(alpha(at: 0)), location: 0))
        if edgeStart > 0, edgeStart < 1 {
            stops.append(.init(color: Color.primary.opacity(lit), location: CGFloat(edgeStart)))
        }
        let edgeEnd = edgeStart + edgeWidth
        if edgeEnd > 0, edgeEnd < 1 {
            stops.append(.init(color: Color.primary.opacity(dim), location: CGFloat(edgeEnd)))
        }
        stops.append(.init(color: Color.primary.opacity(alpha(at: 1)), location: 1))

        return LinearGradient(
            gradient: Gradient(stops: stops),
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

/// Wrapping layout for lyric words, centering each row. Word sizes are cached so the per-frame
/// fill updates don't re-measure text; the cache key covers the font size, weight and line
/// content so it refreshes when the lyrics column settles or a line becomes active. Without
/// the font-size component, unplayed lines kept widths measured during the first (smaller)
/// layout pass and their words overlapped until the line became active.
struct FlowLayout: Layout {
    var horizontalSpacing: CGFloat = 0
    var verticalSpacing: CGFloat = 4
    var fontSize: CGFloat = 0
    var bold: Bool = false
    var contentKey: String = ""

    struct Cache {
        var sizes: [CGSize] = []
        var key: String = ""
    }

    private var cacheKey: String {
        "\(contentKey)|\(fontSize)|\(bold)|\(horizontalSpacing)|\(verticalSpacing)"
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(sizes: subviews.map { $0.sizeThatFits(.unspecified) }, key: cacheKey)
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        if cache.key != cacheKey || cache.sizes.count != subviews.count {
            cache.sizes = subviews.map { $0.sizeThatFits(.unspecified) }
            cache.key = cacheKey
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let sizes = resolvedSizes(subviews: subviews, cache: &cache)
        return arrange(sizes: sizes, maxWidth: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let sizes = resolvedSizes(subviews: subviews, cache: &cache)
        let arrangement = arrange(sizes: sizes, maxWidth: bounds.width)
        for (index, origin) in arrangement.origins.enumerated() {
            let size = sizes[index]
            subviews[index].place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
        }
    }

    private func resolvedSizes(subviews: Subviews, cache: inout Cache) -> [CGSize] {
        if cache.key == cacheKey, cache.sizes.count == subviews.count {
            return cache.sizes
        }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        cache.sizes = sizes
        cache.key = cacheKey
        return sizes
    }

    private func arrange(sizes: [CGSize], maxWidth: CGFloat) -> (size: CGSize, origins: [CGPoint]) {
        let count = sizes.count
        guard count > 0 else { return (.zero, []) }
        let finiteWidth = maxWidth.isFinite && maxWidth > 0
        let widthLimit = finiteWidth ? maxWidth : .greatestFiniteMagnitude

        var rows: [[Int]] = []
        var currentRow: [Int] = []
        var currentLineWidth: CGFloat = 0
        for index in 0..<count {
            let width = sizes[index].width
            let additional = currentRow.isEmpty ? width : horizontalSpacing + width
            if !currentRow.isEmpty, currentLineWidth + additional > widthLimit {
                rows.append(currentRow)
                currentRow = [index]
                currentLineWidth = width
            } else {
                currentRow.append(index)
                currentLineWidth += additional
            }
        }
        if !currentRow.isEmpty { rows.append(currentRow) }

        var origins = [CGPoint](repeating: .zero, count: count)
        var y: CGFloat = 0
        var widestRow: CGFloat = 0
        for row in rows {
            let rowWidth = row.reduce(CGFloat(0)) { $0 + sizes[$1].width }
                + horizontalSpacing * CGFloat(max(row.count - 1, 0))
            let rowHeight = row.map { sizes[$0].height }.max() ?? 0
            let startX: CGFloat = 0
            var x = startX
            for index in row {
                origins[index] = CGPoint(x: x, y: y)
                x += sizes[index].width + horizontalSpacing
            }
            widestRow = max(widestRow, rowWidth)
            y += rowHeight + verticalSpacing
        }
        let totalHeight = max(y - verticalSpacing, 0)
        let totalWidth = finiteWidth ? maxWidth : widestRow
        return (CGSize(width: totalWidth, height: totalHeight), origins)
    }
}
