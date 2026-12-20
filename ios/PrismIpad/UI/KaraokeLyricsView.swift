import Combine
import Foundation
import SwiftUI
import PrismKit

/// Word/syllable-synced karaoke lyrics: each timed word fills progressively with the live
/// playback clock, the active line stays centered, other lines are dimmed, and tapping a
/// line seeks to it. Line-synced lyrics highlight whole lines.
struct KaraokeLyricsView: View {
    let lyrics: Lyrics

    @Environment(AppModel.self) private var model
    @AppStorage("lyricsOffsetMs") private var lyricsOffsetMs = 0.0
    @State private var liveTime: TimeInterval = 0
    @State private var userScrolledRecently = false
    @State private var scrollResetTask: Task<Void, Never>?
    @State private var clock = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { proxy in
            content(size: proxy.size)
        }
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
        .onChange(of: model.player.isPlaying) { _, playing in
            liveTime = model.player.livePosition
            if !playing {
                // Paused: the timer skips updates; resumes smoothly when playback resumes.
                userScrolledRecently = false
            }
        }
    }

    private func content(size: CGSize) -> some View {
        let fontSize = min(max(size.width * 0.058, 21), 32)
        let time = liveTime - lyricsOffsetMs / 1000.0
        let activeIndex = Self.activeLineIndex(in: lyrics.synced, time: time)
        let verticalInset = max(size.height * 0.40, 70)
        return ScrollViewReader { proxy in
            ZStack(alignment: .top) {
                ScrollView {
                    LazyVStack(alignment: .center, spacing: max(fontSize * 0.82, 18)) {
                        ForEach(Array(lyrics.synced.enumerated()), id: \.offset) { index, line in
                            KaraokeLineView(
                                line: line,
                                time: time,
                                isActive: index == activeIndex,
                                hasPassed: activeIndex.map { index < $0 } ?? false,
                                fontSize: fontSize
                            )
                            .id(index)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                model.player.seek(to: max(0, line.time + lyricsOffsetMs / 1000.0))
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, verticalInset)
                    .frame(maxWidth: .infinity)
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
                            scrollResetTask?.cancel()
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
        for (index, line) in lines.enumerated() {
            if line.time <= time + 0.15 {
                result = index
            } else {
                break
            }
        }
        return result
    }
}

private struct KaraokeLineView: View {
    let line: LyricLine
    let time: TimeInterval
    let isActive: Bool
    let hasPassed: Bool
    let fontSize: CGFloat

    var body: some View {
        Group {
            if line.parts.isEmpty {
                Text(line.text)
                    .font(.system(size: fontSize, weight: isActive ? .bold : .semibold))
                    .foregroundStyle(Color.primary.opacity(isActive ? 1.0 : (hasPassed ? 0.22 : 0.34)))
                    .multilineTextAlignment(.center)
                    .lineSpacing(fontSize * 0.18)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else {
                FlowLayout(horizontalSpacing: 0, verticalSpacing: fontSize * 0.22) {
                    ForEach(Array(line.parts.enumerated()), id: \.offset) { _, part in
                        KaraokePartView(
                            part: part,
                            time: time,
                            isActiveLine: isActive,
                            hasPassed: hasPassed,
                            fontSize: fontSize
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: isActive)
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

    private var progress: CGFloat {
        guard isActiveLine else { return 0 }
        let duration = max(part.endTime - part.time, 0.06)
        let value = (time - part.time) / duration
        guard value.isFinite else { return 0 }
        return CGFloat(min(max(value, 0), 1))
    }

    var body: some View {
        let font = Font.system(size: fontSize, weight: isActiveLine ? .bold : .semibold)
        ZStack(alignment: .leading) {
            Text(displayText)
                .font(font)
                .foregroundStyle(baseColor)
            if isActiveLine, progress > 0 {
                Text(displayText)
                    .font(font)
                    .foregroundStyle(Color.primary)
                    .mask(alignment: .leading) {
                        GeometryReader { geometry in
                            Rectangle()
                                .frame(width: geometry.size.width * progress, height: geometry.size.height)
                        }
                    }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var baseColor: Color {
        if isActiveLine {
            return Color.primary.opacity(0.40)
        }
        return Color.primary.opacity(hasPassed ? 0.22 : 0.34)
    }
}

/// Wrapping layout for lyric word tokens, centering each row.
struct FlowLayout: Layout {
    var horizontalSpacing: CGFloat = 0
    var verticalSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        return arrange(subviews: subviews, maxWidth: maxWidth).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arrangement = arrange(subviews: subviews, maxWidth: bounds.width)
        for (index, origin) in arrangement.origins.enumerated() {
            let size = arrangement.sizes[index]
            subviews[index].place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
        }
    }

    private func arrange(
        subviews: Subviews,
        maxWidth: CGFloat
    ) -> (size: CGSize, origins: [CGPoint], sizes: [CGSize]) {
        let count = subviews.count
        guard count > 0 else { return (.zero, [], []) }
        let sizes = (0..<count).map { subviews[$0].sizeThatFits(.unspecified) }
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
            let startX: CGFloat = finiteWidth ? max((maxWidth - rowWidth) / 2, 0) : 0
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
        return (CGSize(width: totalWidth, height: totalHeight), origins, sizes)
    }
}
