import SwiftUI
import Foundation
import PrismKit

struct KineticCamera {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var roll: Double = 0
    var tilt: Double = 0
    var scale: CGFloat = 1
}

// MARK: - Edit style (camera-sway lyric edit, Dot-Play's default for hip hop / rock / sufi)

struct EditKineticStyleView: View {
    let words: [KineticWord]
    let cards: [KineticCard]
    let active: Int
    let time: TimeInterval
    let mood: KineticMood
    let accent: Color
    let ink: Color
    let size: CGSize
    let motionAmount: Double
    let reduceMotion: Bool
    let breakFade: Double

    var body: some View {
        let ci = KineticTimeline.cardIndex(cards, activeWord: active)
        ZStack {
            if mood.texture == .halftone {
                HalftoneTextureView(accent: accent)
            }
            if mood.texture == .glow {
                RadialGradient(
                    colors: [accent.opacity(0.20), Color.clear],
                    center: .center,
                    startRadius: 10,
                    endRadius: min(size.width, size.height) * 0.58
                )
                .allowsHitTesting(false)
            }
            if ci >= 0, cards.indices.contains(ci) {
                let card = cards[ci]
                let camera = cameraState(card: card)
                let idle = isIdle(active: active)
                let cardElapsed = time - words[card.from].start
                let whipProgress = min(1, max(0, cardElapsed / 0.11))
                let whipDirection: CGFloat = card.id % 2 == 0 ? -1 : 1
                let whipOffset: CGFloat = (reduceMotion || idle)
                    ? 0
                    : whipDirection * CGFloat(1 - whipProgress) * size.width * 0.055
                if words.indices.contains(card.ghost) {
                    ghostWord(card: card, camera: camera)
                }
                ZStack {
                    if let prev = outgoingCard(before: card, index: ci) {
                        let elapsed = max(0, time - words[card.from].start)
                        let out = min(1, max(0, elapsed / 0.18))
                        EditCardView(
                            card: prev,
                            words: words,
                            active: prev.to + 1,
                            time: time,
                            mood: mood,
                            accent: accent,
                            ink: ink,
                            size: size,
                            echo: false,
                            outProgress: out,
                            breakFade: breakFade,
                            idle: false,
                            reduceMotion: reduceMotion
                        )
                        .id(prev.id)
                    }
                    EditCardView(
                        card: card,
                        words: words,
                        active: active,
                        time: time,
                        mood: mood,
                        accent: accent,
                        ink: ink,
                        size: size,
                        echo: true,
                        outProgress: 0,
                        breakFade: breakFade,
                        idle: idle,
                        reduceMotion: reduceMotion
                    )
                    EditCardView(
                        card: card,
                        words: words,
                        active: active,
                        time: time,
                        mood: mood,
                        accent: accent,
                        ink: ink,
                        size: size,
                        echo: false,
                        outProgress: 0,
                        breakFade: breakFade,
                        idle: idle,
                        reduceMotion: reduceMotion
                    )
                    .id(card.id)
                }
                .offset(x: whipOffset)
                .rotation3DEffect(
                    .degrees(camera.tilt),
                    axis: (x: 0, y: 1, z: 0),
                    anchor: .center,
                    perspective: 0.55
                )
                .rotationEffect(.degrees(camera.roll))
                .scaleEffect(camera.scale)
                .offset(x: camera.x, y: camera.y)
                .animation(.easeOut(duration: 0.2), value: ci)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func isIdle(active: Int) -> Bool {
        guard active >= 0, active + 1 < words.count, words.indices.contains(active) else { return false }
        let current = words[active]
        let next = words[active + 1]
        return time > current.end + 1.2 && next.start - time > 1.5
    }

    private func outgoingCard(before card: KineticCard, index: Int) -> KineticCard? {
        guard index > 0, cards.indices.contains(index - 1) else { return nil }
        let prev = cards[index - 1]
        guard words.indices.contains(card.from), words.indices.contains(prev.to) else { return nil }
        let gap = words[card.from].start - words[prev.to].end
        let elapsed = time - words[card.from].start
        guard gap < KineticTimeline.breakMin, elapsed >= 0, elapsed < 0.18 else { return nil }
        return prev
    }

    private func cameraState(card: KineticCard) -> KineticCamera {
        guard !reduceMotion, motionAmount > 0.01, words.indices.contains(card.from), words.indices.contains(card.to) else {
            return KineticCamera()
        }
        let a = CGFloat(motionAmount)
        let minDim = min(size.width, size.height)
        let rate = 1.1 + card.energy * 1.5
        let sway = sin(time * rate + Double(card.id) * 0.7)
        let bob = cos(time * 0.8 + Double(card.id) * 0.4)
        let x = CGFloat(sway) * minDim * 0.016 * a
        let y = CGFloat(bob) * minDim * 0.010 * a
        let tilt = -sway * 3.5 * motionAmount
        let roll = sway * 1.4 * motionAmount
        let span = max(0.4, words[card.to].end - words[card.from].start)
        let progress = min(1, max(0, (time - words[card.from].start) / span))
        var push = 0.05 * progress
        let sinceCardStart = time - words[card.from].start
        if sinceCardStart >= 0 {
            let cutKick = exp(-sinceCardStart / 0.09)
            push += 0.025 * cutKick * (0.4 + card.energy)
        }
        if card.hero >= 0, words.indices.contains(card.hero), time >= words[card.hero].start {
            let kick = exp(-(time - words[card.hero].start) / 0.09)
            push += 0.03 * kick
        }
        let scale = 1 + CGFloat(push) * a
        return KineticCamera(x: x, y: y, roll: roll, tilt: tilt, scale: scale)
    }

    @ViewBuilder
    private func ghostWord(card: KineticCard, camera: KineticCamera) -> some View {
        if words.indices.contains(card.ghost) {
            let word = words[card.ghost]
            let text = kineticShown(word.text, mood: mood, indic: word.isIndic)
            let minDim = min(size.width, size.height)
            let units = max(KineticTimeline.glyphUnits(text), 1)
            let fontSize = max(40, min(minDim * 0.44, (size.width * 1.15) / (units * 0.62)))
            let alignment: Alignment = card.align == 0 ? .leading : (card.align == 2 ? .trailing : .center)
            OutlinedText(
                text: text,
                font: mood.font(size: fontSize, heavy: true),
                color: ink.opacity(0.10),
                lineWidth: max(1.5, fontSize * 0.012)
            )
            .frame(width: size.width * 0.86, alignment: alignment)
            .offset(x: -camera.x * 0.45, y: 0)
        }
    }
}

struct EditCardView: View {
    let card: KineticCard
    let words: [KineticWord]
    let active: Int
    let time: TimeInterval
    let mood: KineticMood
    let accent: Color
    let ink: Color
    let size: CGSize
    let echo: Bool
    let outProgress: Double
    let breakFade: Double
    let idle: Bool
    let reduceMotion: Bool

    private var minDim: CGFloat { min(size.width, size.height) }
    private var isOutgoing: Bool { outProgress > 0 }

    private var horizontalAlignment: HorizontalAlignment {
        switch card.align {
        case 0: return .leading
        case 2: return .trailing
        default: return .center
        }
    }

    private var frameAlignment: Alignment {
        switch card.align {
        case 0: return .leading
        case 2: return .trailing
        default: return .center
        }
    }

    private var contentOpacity: Double {
        if echo { return idle ? 0 : 0.20 }
        if isOutgoing { return max(0, 1 - outProgress) }
        return idle ? 0.25 : breakFade
    }

    private var shiftOffset: CGFloat {
        switch card.shift {
        case 0: return -minDim * 0.06
        case 2: return minDim * 0.06
        default: return 0
        }
    }

    var body: some View {
        cardLayout()
            .rotationEffect(.degrees(card.tilt ? -3 : 0))
            .offset(y: shiftOffset)
            .blur(radius: isOutgoing && !echo ? CGFloat(outProgress) * 4 : 0)
            .offset(
                x: isOutgoing && !echo ? -CGFloat(outProgress) * 20 : (echo ? 6 : 0),
                y: echo ? 6 : 0
            )
            .opacity(contentOpacity)
            .scaleEffect(idle && !echo ? 0.985 : 1)
    }

    @ViewBuilder
    private func cardLayout() -> some View {
        switch card.layout {
        case .hero, .stack:
            stackLayout()
        case .ladder:
            ladderLayout()
        case .stair:
            stairLayout()
        case .split:
            splitLayout()
        case .side:
            sideLayout()
        }
    }

    private func fontSize(for row: KineticRow, sideHero: Bool = false) -> CGFloat {
        let maxSize: CGFloat
        switch row.tier {
        case .hero: maxSize = minDim * 0.32
        case .main: maxSize = minDim * 0.13
        case .small: maxSize = minDim * 0.055
        }
        let k: CGFloat = mood.isCondensed ? 0.50 : 0.62
        let avail = size.width * 0.78
        let fit = avail / max(row.chars * k, 1)
        if sideHero {
            let sideMax = min(minDim * 0.18, (size.height * 0.82) / max(row.chars * 0.62, 1))
            return max(12, min(sideMax, fit))
        }
        return max(12, min(maxSize, fit))
    }

    private func rowView(_ row: KineticRow, sideHero: Bool = false) -> EditRowView {
        EditRowView(
            row: row,
            words: words,
            active: active,
            time: time,
            mood: mood,
            accent: accent,
            ink: ink,
            fontSize: fontSize(for: row, sideHero: sideHero),
            echo: echo,
            reduceMotion: reduceMotion
        )
    }

    private func stackLayout() -> some View {
        VStack(alignment: horizontalAlignment, spacing: max(2, minDim * 0.006)) {
            ForEach(card.rows) { row in
                rowView(row)
            }
        }
        .frame(width: size.width * 0.78, alignment: frameAlignment)
        .frame(width: size.width, height: size.height, alignment: frameAlignment)
    }

    private func ladderLayout() -> some View {
        VStack(alignment: horizontalAlignment, spacing: max(2, minDim * 0.006)) {
            ForEach(card.rows.indices, id: \.self) { index in
                let row = card.rows[index]
                rowView(row)
                    .padding(.leading, card.align == 2 ? 0 : CGFloat(index) * size.width * 0.04)
                    .padding(.trailing, card.align == 2 ? CGFloat(index) * size.width * 0.04 : 0)
            }
        }
        .frame(width: size.width * 0.80, alignment: frameAlignment)
        .frame(width: size.width, height: size.height, alignment: frameAlignment)
    }

    private func stairLayout() -> some View {
        let count = CGFloat(max(card.rows.count - 1, 1))
        return VStack(alignment: .center, spacing: max(2, minDim * 0.006)) {
            ForEach(card.rows.indices, id: \.self) { index in
                rowView(card.rows[index])
                    .offset(x: (CGFloat(index) - count / 2) * size.width * 0.05)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .center)
    }

    private func splitLayout() -> some View {
        let rows = card.rows
        let topCount = max(1, rows.count / 2)
        let topRows = Array(rows.prefix(topCount))
        let bottomRows = Array(rows.dropFirst(topCount))
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: max(2, minDim * 0.006)) {
                ForEach(topRows) { row in
                    HStack(spacing: 0) {
                        rowView(row)
                        Spacer(minLength: 0)
                    }
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: max(2, minDim * 0.006)) {
                ForEach(bottomRows) { row in
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        rowView(row)
                    }
                }
            }
        }
        .frame(width: size.width * 0.82, height: size.height * 0.74)
        .frame(width: size.width, height: size.height, alignment: .center)
    }

    private func sideLayout() -> some View {
        let heroRows = card.rows.filter { $0.tier == .hero }
        let otherRows = card.rows.filter { $0.tier != .hero }
        return HStack(alignment: .center, spacing: size.width * 0.03) {
            if card.align == 2 {
                ForEach(heroRows) { row in
                    sideHeroRow(row, angle: -90)
                }
            }
            VStack(alignment: card.align == 2 ? .trailing : .leading, spacing: max(2, minDim * 0.006)) {
                ForEach(otherRows) { row in
                    rowView(row)
                }
            }
            if card.align != 2 {
                ForEach(heroRows) { row in
                    sideHeroRow(row, angle: 90)
                }
            }
        }
        .frame(width: size.width * 0.88, height: size.height, alignment: .center)
        .frame(width: size.width, height: size.height, alignment: .center)
    }

    private func sideHeroRow(_ row: KineticRow, angle: Double) -> some View {
        let fs = fontSize(for: row, sideHero: true)
        let textWidth = row.chars * fs * 0.62
        return rowView(row, sideHero: true)
            .fixedSize()
            .rotationEffect(.degrees(angle))
            .frame(width: fs * 1.25, height: max(fs * 1.25, textWidth))
    }
}

private enum EditWordState: Equatable {
    case past
    case active
    case future
}

struct EditRowView: View {
    let row: KineticRow
    let words: [KineticWord]
    let active: Int
    let time: TimeInterval
    let mood: KineticMood
    let accent: Color
    let ink: Color
    let fontSize: CGFloat
    let echo: Bool
    let reduceMotion: Bool

    private var rowWords: [KineticWord] {
        guard words.indices.contains(row.from), words.indices.contains(row.to), row.from <= row.to else { return [] }
        return Array(words[row.from...row.to])
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: fontSize * 0.28) {
            ForEach(rowWords) { word in
                wordView(word)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func state(for word: KineticWord) -> EditWordState {
        if word.id > active { return .future }
        if word.id == active { return .active }
        return .past
    }

    @ViewBuilder
    private func wordView(_ word: KineticWord) -> some View {
        let isHero = row.tier == .hero
        let text = kineticShown(word.text, mood: mood, indic: word.isIndic)
        let heavy = isHero || (row.tier == .main && row.heavy)
        let font = mood.font(size: fontSize, heavy: heavy)
        let base = isHero ? accent : ink
        let wordState = state(for: word)
        if wordState == .future {
            Text(text)
                .font(font)
                .foregroundStyle(base)
                .fixedSize()
                .opacity(0)
        } else if echo {
            OutlinedText(
                text: text,
                font: font,
                color: base,
                lineWidth: max(0.8, fontSize * 0.016)
            )
        } else if wordState == .past {
            Text(text)
                .font(font)
                .foregroundStyle(base.opacity(mood == .romantic ? 0.62 : 0.5))
                .fixedSize()
                .scaleEffect(isHero && word.duration >= 0.6 ? 1.08 : 1)
        } else {
            activeWordView(word: word, text: text, font: font, base: base, isHero: isHero)
        }
    }

    private func activeWordView(word: KineticWord, text: String, font: Font, base: Color, isHero: Bool) -> some View {
        let p = KineticTimeline.wordProgress(word, time: time)
        let stops: [Gradient.Stop] = [
            .init(color: base, location: 0),
            .init(color: base, location: min(max(p, 0.001), 0.999)),
            .init(color: base.opacity(0.38), location: min(max(p, 0.001) + 0.05, 1.0))
        ]
        let entrance = KineticTimeline.entrance(for: mood, word: word, isHero: isHero)
        let entranceP = KineticTimeline.entranceProgress(entrance, time: time, word: word)
        let direction: CGFloat = word.id % 2 == 0 ? 1 : -1
        var pose = KineticTimeline.entrancePose(
            entrance,
            progress: entranceP,
            fontSize: fontSize,
            direction: direction,
            reduceMotion: reduceMotion
        )
        if isHero && word.duration >= 0.6 && !reduceMotion {
            let hold = 1 + 0.08 * CGFloat(p)
            pose.scaleX *= hold
            pose.scaleY *= hold
        }
        return Text(text)
            .font(font)
            .foregroundStyle(LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing))
            .fixedSize()
            .shadow(color: isHero && mood.texture == .glow ? accent.opacity(0.55) : Color.clear, radius: fontSize * 0.35)
            .overlay(alignment: .bottom) {
                if isHero {
                    heroBar(progress: p)
                }
            }
            .scaleEffect(x: pose.scaleX, y: pose.scaleY)
            .rotationEffect(.degrees(pose.rotation))
            .rotation3DEffect(.degrees(pose.rotationX), axis: (x: 1, y: 0, z: 0), anchor: .center, perspective: 0.6)
            .offset(x: pose.offsetX, y: pose.offsetY)
            .opacity(pose.opacity)
    }

    private func heroBar(progress: Double) -> some View {
        GeometryReader { geo in
            Capsule()
                .fill(accent)
                .frame(width: geo.size.width * CGFloat(min(max(progress, 0), 1)), height: max(2, fontSize * 0.07))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .offset(y: max(2, fontSize * 0.12))
        }
    }
}

// MARK: - Fade style (romantic, centered serif cards that fade from soft to sharp)

struct FadeKineticStyleView: View {
    let words: [KineticWord]
    let cards: [KineticCard]
    let active: Int
    let time: TimeInterval
    let mood: KineticMood
    let accent: Color
    let ink: Color
    let size: CGSize
    let breakFade: Double

    var body: some View {
        let ci = KineticTimeline.cardIndex(cards, activeWord: active)
        ZStack {
            if ci >= 0, cards.indices.contains(ci) {
                let card = cards[ci]
                if ci > 0, words.indices.contains(card.from), words.indices.contains(cards[ci - 1].to) {
                    let prev = cards[ci - 1]
                    let gap = words[card.from].start - words[prev.to].end
                    let elapsed = time - words[card.from].start
                    if gap < KineticTimeline.breakMin, elapsed >= 0, elapsed < 0.45 {
                        FadeCardView(
                            card: prev,
                            words: words,
                            active: prev.to + 1,
                            time: time,
                            accent: accent,
                            ink: ink,
                            size: size,
                            outProgress: min(1, max(0, elapsed / 0.45))
                        )
                        .id(prev.id)
                    }
                }
                FadeCardView(
                    card: card,
                    words: words,
                    active: active,
                    time: time,
                    accent: accent,
                    ink: ink,
                    size: size,
                    outProgress: 0
                )
                .id(card.id)
            }
        }
        .opacity(breakFade)
        .frame(width: size.width, height: size.height)
        .animation(.easeOut(duration: 0.2), value: ci)
    }
}

struct FadeCardView: View {
    let card: KineticCard
    let words: [KineticWord]
    let active: Int
    let time: TimeInterval
    let accent: Color
    let ink: Color
    let size: CGSize
    let outProgress: Double

    private var minDim: CGFloat { min(size.width, size.height) }
    private var isOut: Bool { outProgress > 0 }

    var body: some View {
        VStack(spacing: minDim * 0.002) {
            ForEach(card.rows) { row in
                FadeRowView(
                    row: row,
                    words: words,
                    active: active,
                    time: time,
                    accent: accent,
                    ink: ink,
                    size: size
                )
            }
        }
        .frame(width: size.width, height: size.height)
        .opacity(isOut ? max(0, 1 - outProgress) : 1)
        .blur(radius: isOut ? CGFloat(outProgress) * 12 : 0)
        .offset(y: isOut ? -CGFloat(outProgress) * minDim * 0.022 : 0)
    }
}

struct FadeRowView: View {
    let row: KineticRow
    let words: [KineticWord]
    let active: Int
    let time: TimeInterval
    let accent: Color
    let ink: Color
    let size: CGSize

    private var minDim: CGFloat { min(size.width, size.height) }

    private var rowWords: [KineticWord] {
        guard words.indices.contains(row.from), words.indices.contains(row.to), row.from <= row.to else { return [] }
        return Array(words[row.from...row.to])
    }

    private var fontSize: CGFloat {
        let maxSize: CGFloat
        let k: CGFloat
        switch row.tier {
        case .hero:
            maxSize = minDim * 0.24
            k = 0.78
        case .main:
            maxSize = minDim * 0.12
            k = 0.5
        case .small:
            maxSize = minDim * 0.042
            k = 0.9
        }
        let fit = size.width * 0.76 / max(row.chars * k, 1)
        return max(12, min(maxSize, fit))
    }

    private var font: Font {
        switch row.tier {
        case .hero:
            if rowWords.contains(where: { $0.isIndic }) {
                return .system(size: fontSize, weight: .regular, design: .serif).italic()
            }
            return .custom("SnellRoundhand", size: fontSize)
        case .main:
            return .system(size: fontSize, weight: row.heavy ? .semibold : .medium, design: .serif).italic()
        case .small:
            return .system(size: fontSize, weight: .medium, design: .serif)
        }
    }

    private var kerningValue: CGFloat {
        row.tier == .small ? fontSize * 0.32 : 0
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: fontSize * 0.26) {
            ForEach(rowWords) { word in
                wordView(word)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .opacity(row.tier == .small ? 0.78 : 1)
    }

    private func displayedText(_ word: KineticWord) -> String {
        if row.tier == .small && !word.isIndic {
            return word.text.uppercased()
        }
        return kineticShown(word.text, mood: .romantic, indic: word.isIndic)
    }

    @ViewBuilder
    private func wordView(_ word: KineticWord) -> some View {
        let text = displayedText(word)
        if word.id > active {
            Text(text)
                .font(font)
                .kerning(kerningValue)
                .foregroundStyle(ink)
                .fixedSize()
                .opacity(0)
        } else if word.id == active {
            let u = min(1, max(0, (time - word.start) / 0.32))
            let breath = 0.85 + 0.15 * sin(time * 2.6)
            Text(text)
                .font(font)
                .kerning(kerningValue)
                .foregroundStyle(ink)
                .fixedSize()
                .shadow(color: accent.opacity(0.78), radius: minDim * 0.02 * CGFloat(breath))
                .scaleEffect(0.97 + 0.03 * CGFloat(u))
                .opacity(u)
                .blur(radius: CGFloat(1 - u) * 10)
                .offset(y: CGFloat(1 - u) * minDim * 0.009)
        } else {
            Text(text)
                .font(font)
                .kerning(kerningValue)
                .foregroundStyle(ink)
                .fixedSize()
                .opacity(0.8)
        }
    }
}

// MARK: - Lens style (fisheye stack with an accent box on the sung word)

struct LensKineticStyleView: View {
    let words: [KineticWord]
    let active: Int
    let time: TimeInterval
    let mood: KineticMood
    let accent: Color
    let ink: Color
    let size: CGSize
    let motionAmount: Double
    let reduceMotion: Bool
    let breakFade: Double

    private struct Group {
        let from: Int
        let to: Int
        let lineFrom: Int
        let lineTo: Int
    }

    private var group: Group? {
        guard active >= 0, words.indices.contains(active) else { return nil }
        let line = words[active].lineIndex
        var lineFrom = active
        while lineFrom > 0 && words[lineFrom - 1].lineIndex == line { lineFrom -= 1 }
        var lineTo = active
        while lineTo + 1 < words.count && words[lineTo + 1].lineIndex == line { lineTo += 1 }
        let from = lineFrom + ((active - lineFrom) / 3) * 3
        let to = min(from + 2, lineTo)
        return Group(from: from, to: to, lineFrom: lineFrom, lineTo: lineTo)
    }

    private var gapDim: Double {
        guard active >= 0, words.indices.contains(active) else { return 0 }
        let word = words[active]
        let next = active + 1 < words.count ? words[active + 1] : nil
        guard word.isLast || next == nil else { return 0 }
        let gap = next.map { $0.start - word.end } ?? 999
        guard gap > 2.5 else { return 0 }
        let x = min(1, max(0, (time - word.end) / 0.4))
        return x * x * (3 - 2 * x)
    }

    private var baseFont: CGFloat {
        max(12, min(size.height * 0.16, size.width * 0.13))
    }

    private var lensScale: CGFloat {
        guard !reduceMotion else { return 1 }
        let strength = 0.32 * (0.5 + 0.5 * motionAmount)
        return 1 + CGFloat(strength) * 0.10
    }

    var body: some View {
        ZStack {
            if let group {
                let upper = max(group.from, min(active, group.to))
                let stackWords = Array(words[group.from...upper])
                VStack(spacing: baseFont * 0.12) {
                    ForEach(stackWords.indices, id: \.self) { index in
                        lensRow(
                            word: stackWords[index],
                            base: baseFont,
                            bulge: bulge(for: index, count: stackWords.count)
                        )
                        .id(stackWords[index].id)
                    }
                }
                .scaleEffect(lensScale)
                .opacity((1 - gapDim * 0.5) * breakFade)
                .animation(.spring(response: 0.26, dampingFraction: 0.72), value: active)
                .animation(.spring(response: 0.26, dampingFraction: 0.72), value: group.from)
            }
            RadialGradient(
                colors: [Color.clear, Color.black.opacity(0.26)],
                center: .center,
                startRadius: min(size.width, size.height) * 0.34,
                endRadius: min(size.width, size.height) * 0.68
            )
            .allowsHitTesting(false)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func bulge(for index: Int, count: Int) -> CGFloat {
        guard count > 1 else { return 1 }
        let center = CGFloat(count - 1) / 2
        let distance = abs(CGFloat(index) - center)
        let strength = reduceMotion ? 0.45 : (0.55 + 0.45 * motionAmount)
        let factor = 1 - min(1, distance / 1.5)
        return 1 + CGFloat(0.14 * strength) * factor
    }

    private func lensRow(word: KineticWord, base: CGFloat, bulge: CGFloat) -> some View {
        let text = kineticShown(word.text, mood: mood, indic: word.isIndic)
        let letters = KineticTimeline.letterCount(word.text)
        let tier: CGFloat = KineticTimeline.isFiller(word.text) ? 0.62 : (letters >= 6 ? 1.25 : 1.0)
        let fit = size.width * 0.80 / max(KineticTimeline.glyphUnits(text) * 0.62, 1)
        let fontSize = max(12, min(base * tier, fit))
        let isActive = word.id == active
        let p = isActive ? KineticTimeline.wordProgress(word, time: time) : 1.0
        let pop: CGFloat = {
            guard isActive, !reduceMotion else { return 1 }
            let u = min(1, max(0, (time - word.start) / 0.16))
            return 1 + 0.35 * CGFloat(1 - u)
        }()
        let nearBlack = Color(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 13.0 / 255.0)
        return HStack(spacing: fontSize * 0.22) {
            Text(text)
                .font(mood.font(size: fontSize, heavy: true))
                .kerning(mood == .electronic && !word.isIndic ? fontSize * 0.04 : 0)
                .foregroundStyle(isActive ? nearBlack : accent)
                .padding(.horizontal, isActive ? fontSize * 0.28 : 0)
                .padding(.vertical, isActive ? fontSize * 0.12 : 0)
                .background {
                    if isActive {
                        RoundedRectangle(cornerRadius: fontSize * 0.08, style: .continuous)
                            .fill(accent)
                    }
                }
            if let symbol = KineticIcons.symbol(for: word.text) {
                Image(systemName: symbol)
                    .font(.system(size: fontSize * 0.62, weight: .semibold))
                    .foregroundStyle(accent)
            }
        }
        .scaleEffect(pop * bulge)
        .opacity(isActive ? 0.45 + 0.55 * p : 1)
        .shadow(color: isActive ? accent.opacity(0.45) : Color.clear, radius: fontSize * 0.3)
        .transition(.asymmetric(insertion: .scale(scale: 1.25).combined(with: .opacity), removal: .opacity))
    }
}

// MARK: - Dust style (words gather out of drifting album-colour dust)

struct DustKineticStyleView: View {
    let words: [KineticWord]
    let active: Int
    let time: TimeInterval
    let mood: KineticMood
    let accent: Color
    let ink: Color
    let size: CGSize
    let reduceMotion: Bool
    let breakFade: Double
    let lineOnly: Bool

    var body: some View {
        ZStack {
            if lineOnly {
                lineModeContent()
            } else {
                wordModeContent()
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private struct Group {
        let from: Int
        let to: Int
    }

    private func group(for index: Int) -> Group {
        let line = words[index].lineIndex
        var lineFrom = index
        while lineFrom > 0 && words[lineFrom - 1].lineIndex == line { lineFrom -= 1 }
        var lineTo = index
        while lineTo + 1 < words.count && words[lineTo + 1].lineIndex == line { lineTo += 1 }
        let from = lineFrom + ((index - lineFrom) / 3) * 3
        return Group(from: from, to: min(from + 2, lineTo))
    }

    private func baseFont(count: Int) -> CGFloat {
        let base = max(12, min(size.height * 0.15, size.width * 0.12))
        let fitHeight = size.height * 0.86 / (CGFloat(max(count, 1)) * 1.25)
        return max(12, min(base, fitHeight))
    }

    @ViewBuilder
    private func wordModeContent() -> some View {
        if active >= 0, words.indices.contains(active) {
            let g = group(for: active)
            let upper = max(g.from, min(active, g.to))
            let stackWords = Array(words[g.from...upper])
            let base = baseFont(count: stackWords.count)
            let activeWord = words[active]
            let sinceOnset = time - activeWord.start
            let bloom: Double = reduceMotion ? 0 : max(0, 1 - min(1, sinceOnset / 0.9))
            ZStack {
                RadialGradient(
                    colors: [accent.opacity(0.20 * bloom), Color.clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: min(size.width, size.height) * 0.42
                )
                .allowsHitTesting(false)
                VStack(spacing: base * 0.14) {
                    ForEach(stackWords) { word in
                        dustWord(word: word, base: base)
                    }
                }
                .opacity(breakFade)
                .animation(.easeOut(duration: 0.35), value: g.from)
                .animation(.easeOut(duration: 0.2), value: active)
            }
        }
    }

    private func dustWord(word: KineticWord, base: CGFloat) -> some View {
        let text = kineticShown(word.text, mood: mood, indic: word.isIndic)
        let letters = KineticTimeline.letterCount(word.text)
        let tier: CGFloat = KineticTimeline.isFiller(word.text) ? 0.62 : (letters >= 6 ? 1.2 : 1.0)
        let fit = size.width * 0.82 / max(KineticTimeline.glyphUnits(text) * 0.62, 1)
        let fontSize = max(12, min(base * tier, fit))
        let isActive = word.id == active
        let u = reduceMotion ? 1.0 : min(1, max(0, (time - word.start) / 0.30))
        let p = isActive ? KineticTimeline.wordProgress(word, time: time) : 1.0
        let handover: Double = {
            guard !isActive, word.id == active - 1 else { return 0 }
            return min(1, max(0, (time - word.end) / 0.15))
        }()
        return Text(text)
            .font(mood.font(size: fontSize, heavy: true))
            .foregroundStyle(dustForeground(isActive: isActive, progress: p, handover: handover))
            .shadow(color: isActive ? accent.opacity(0.5) : Color.clear, radius: fontSize * 0.30)
            .opacity(isActive ? (0.35 + 0.65 * u) : 0.88)
            .blur(radius: CGFloat(1 - u) * 9)
            .scaleEffect(reduceMotion ? 1 : 1.15 - 0.15 * CGFloat(u))
            .fixedSize()
            .transition(.opacity)
    }

    private func dustForeground(isActive: Bool, progress: Double, handover: Double) -> AnyShapeStyle {
        if isActive {
            let stops: [Gradient.Stop] = [
                .init(color: accent, location: 0),
                .init(color: accent, location: min(max(progress, 0.001), 0.999)),
                .init(color: accent.opacity(0.55), location: min(max(progress, 0.001) + 0.05, 1.0))
            ]
            return AnyShapeStyle(LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing))
        }
        if handover > 0 && handover < 1 {
            return AnyShapeStyle(accent.kineticMix(with: ink.opacity(0.88), by: handover))
        }
        return AnyShapeStyle(ink.opacity(0.88))
    }

    private func lineBaseFont(count: Int) -> CGFloat {
        let base = max(12, min(size.height * 0.15, size.width * 0.12))
        let fitHeight = size.height * 0.86 / (CGFloat(max(count, 1)) * 1.25)
        return max(14, min(base, fitHeight))
    }

    @ViewBuilder
    private func lineModeContent() -> some View {
        if active >= 0, words.indices.contains(active) {
            let line = words[active].lineIndex
            let units = words.filter { $0.lineIndex == line }
            let base = lineBaseFont(count: units.count)
            VStack(spacing: base * 0.14) {
                ForEach(units) { unit in
                    lineUnitView(unit: unit, base: base)
                }
            }
            .id(line)
            .opacity(breakFade)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.35), value: line)
        }
    }

    private func lineUnitView(unit: KineticWord, base: CGFloat) -> some View {
        let text = kineticShown(unit.text, mood: mood, indic: unit.isIndic)
        let fit = size.width * 0.82 / max(KineticTimeline.glyphUnits(text) * 0.62, 1)
        let fontSize = max(12, min(base, fit))
        let isActive = unit.id == active
        let isFuture = unit.start > time + 0.03
        let u = reduceMotion ? 1.0 : min(1, max(0, (time - unit.start) / 0.30))
        return Text(text)
            .font(mood.font(size: fontSize, heavy: true))
            .foregroundStyle(isActive ? AnyShapeStyle(accent) : AnyShapeStyle(ink.opacity(0.88)))
            .shadow(color: isActive ? accent.opacity(0.7) : Color.clear, radius: fontSize * 0.35)
            .multilineTextAlignment(.center)
            .opacity(isFuture ? 0 : 0.3 + 0.7 * u)
            .blur(radius: CGFloat(1 - u) * 8)
            .offset(y: CGFloat(1 - u) * 10)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Typewriter style (line by line, letters typed with a blinking accent cursor)

struct TypewriterKineticStyleView: View {
    let words: [KineticWord]
    let active: Int
    let time: TimeInterval
    let mood: KineticMood
    let accent: Color
    let ink: Color
    let size: CGSize
    let reduceMotion: Bool
    let breakFade: Double

    var body: some View {
        let minDim = min(size.width, size.height)
        let lineFont = max(18, min(minDim * 0.08, size.width * 0.09))
        let prevFont = max(12, min(minDim * 0.034, size.width * 0.045))
        VStack(alignment: .leading, spacing: minDim * 0.024) {
            if active >= 0, words.indices.contains(active) {
                let line = words[active].lineIndex
                let lineWords = words.filter { $0.lineIndex == line }
                let lineStart = lineWords.first?.start ?? 0
                let lineIn: Double = reduceMotion ? 1 : min(1, max(0, (time - lineStart) / 0.34))
                if let prevWords = previousLineWords(before: line), !prevWords.isEmpty {
                    Text(prevWords.map { kineticShown($0.text, mood: mood, indic: $0.isIndic) }.joined(separator: " "))
                        .font(mood.font(size: prevFont, heavy: true))
                        .foregroundStyle(ink.opacity(0.32))
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                }
                lineText(active: active, lineFont: lineFont)
                    .font(mood.font(size: lineFont, heavy: true))
                    .lineSpacing(lineFont * 0.12)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(lineIn)
                    .offset(y: CGFloat(1 - lineIn) * 12)
            } else {
                Text("▌")
                    .font(mood.font(size: lineFont, heavy: true))
                    .foregroundStyle(accent)
            }
        }
        .frame(width: min(size.width * 0.82, 1400), alignment: .leading)
        .opacity(breakFade)
    }

    private func previousLineWords(before line: Int) -> [KineticWord]? {
        guard let lastPrev = words.last(where: { $0.lineIndex < line }) else { return nil }
        let prevLine = lastPrev.lineIndex
        return words.filter { $0.lineIndex == prevLine }
    }

    private func lineText(active: Int, lineFont: CGFloat) -> Text {
        let line = words[active].lineIndex
        let lineWords = words.filter { $0.lineIndex == line }
        guard let activePos = lineWords.firstIndex(where: { $0.id == active }) else {
            return Text("")
        }
        let current = lineWords[activePos]
        let p = KineticTimeline.wordProgress(current, time: time)
        let shownText = kineticShown(current.text, mood: mood, indic: current.isIndic)
        let count = max(1, Int(ceil(p * Double(shownText.count))))
        let prefix = String(shownText.prefix(count))
        var result = Text("")
        for word in lineWords.prefix(activePos) {
            let text = kineticShown(word.text, mood: mood, indic: word.isIndic)
            result = result + Text(text + " ").foregroundColor(ink.opacity(0.96))
        }
        result = result + Text(prefix).foregroundColor(Color.white)
        let blink: Double = reduceMotion ? 1 : (time.truncatingRemainder(dividingBy: 1.05) < 0.5 ? 1 : 0.15)
        result = result + Text("▌").foregroundColor(accent.opacity(blink))
        return result
    }
}

// MARK: - Cascade style (lyric lines on cube faces, folding line by line)

struct CascadeKineticStyleView: View {
    let words: [KineticWord]
    let lines: [KineticLine]
    let active: Int
    let time: TimeInterval
    let mood: KineticMood
    let accent: Color
    let ink: Color
    let size: CGSize
    let breakFade: Double

    private var faceSize: CGFloat { min(size.width, size.height) * 0.58 }
    private var center: CGPoint { CGPoint(x: size.width * 0.56, y: size.height * 0.58) }

    private var frontIndex: Int {
        guard !lines.isEmpty else { return -1 }
        var cur = -1
        for (index, line) in lines.enumerated() {
            if line.from <= active { cur = index } else { break }
        }
        if cur < 0 { return -1 }
        if cur + 1 < lines.count {
            let next = lines[cur + 1]
            let gap = max(0, next.start - lines[cur].end)
            let turnStart = next.start - min(next.turn, gap)
            if time >= turnStart { return cur + 1 }
        }
        return cur
    }

    private var turnProgress: Double {
        let front = frontIndex
        guard front > 0, front < lines.count else { return 1 }
        let cur = lines[front]
        let prev = lines[front - 1]
        let gap = max(0, cur.start - prev.end)
        let duration = min(cur.turn, gap)
        if duration <= 0.001 || time >= cur.start { return 1 }
        let start = cur.start - duration
        return min(1, max(0, (time - start) / duration))
    }

    var body: some View {
        ZStack {
            if frontIndex >= 0, lines.indices.contains(frontIndex) {
                let front = lines[frontIndex]
                let p = turnProgress
                if frontIndex > 0 {
                    let prev = lines[frontIndex - 1]
                    previousFace(prev, progress: p)
                }
                frontFace(front, progress: p)
            }
        }
        .frame(width: size.width, height: size.height)
        .opacity(breakFade)
        .clipped()
    }

    private func frontFace(_ line: KineticLine, progress: Double) -> some View {
        let even = line.id % 2 == 0
        let arrive = CGFloat(1 - progress)
        let angle = 68.0 * (1 - progress)
        let offsetX = even ? faceSize * 0.55 * arrive : 0
        let offsetY = even ? 0 : faceSize * 0.55 * arrive
        let axis: (x: CGFloat, y: CGFloat, z: CGFloat) = even ? (x: 0, y: 1, z: 0) : (x: 1, y: 0, z: 0)
        let anchor: UnitPoint = even ? .trailing : .bottom
        return CascadeFaceView(
            line: line,
            words: words,
            active: active,
            time: time,
            mood: mood,
            accent: accent,
            ink: ink,
            faceSize: faceSize
        )
        .frame(width: faceSize, height: faceSize)
        .rotation3DEffect(
            .degrees(even ? -angle : angle),
            axis: axis,
            anchor: anchor,
            perspective: 0.55
        )
        .opacity(0.25 + 0.75 * progress)
        .position(x: center.x + offsetX, y: center.y + offsetY)
        .zIndex(2)
    }

    private func previousFace(_ line: KineticLine, progress: Double) -> some View {
        let even = line.id % 2 == 0
        let p = CGFloat(progress)
        let angle = 68.0 * progress
        let offsetX = even ? -faceSize * 0.55 * p : 0
        let offsetY = even ? 0 : -faceSize * 0.55 * p
        let axis: (x: CGFloat, y: CGFloat, z: CGFloat) = even ? (x: 0, y: 1, z: 0) : (x: 1, y: 0, z: 0)
        let anchor: UnitPoint = even ? .leading : .top
        return CascadeFaceView(
            line: line,
            words: words,
            active: words.count,
            time: time,
            mood: mood,
            accent: accent,
            ink: ink,
            faceSize: faceSize
        )
        .frame(width: faceSize, height: faceSize)
        .rotation3DEffect(
            .degrees(even ? angle : -angle),
            axis: axis,
            anchor: anchor,
            perspective: 0.55
        )
        .opacity(1 - 0.4 * progress)
        .blur(radius: max(1, faceSize * 0.003))
        .position(x: center.x + offsetX, y: center.y + offsetY)
        .zIndex(1)
    }
}

struct CascadeFaceView: View {
    let line: KineticLine
    let words: [KineticWord]
    let active: Int
    let time: TimeInterval
    let mood: KineticMood
    let accent: Color
    let ink: Color
    let faceSize: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: faceSize * 0.006) {
            ForEach(line.rows) { row in
                CascadeRowView(
                    row: row,
                    words: words,
                    hero: line.hero,
                    time: time,
                    mood: mood,
                    accent: accent,
                    ink: ink,
                    faceSize: faceSize
                )
            }
        }
        .padding(faceSize * 0.03)
        .frame(width: faceSize, height: faceSize, alignment: .topLeading)
    }
}

struct CascadeRowView: View {
    let row: KineticRow
    let words: [KineticWord]
    let hero: Int
    let time: TimeInterval
    let mood: KineticMood
    let accent: Color
    let ink: Color
    let faceSize: CGFloat

    private var rowWords: [KineticWord] {
        guard words.indices.contains(row.from), words.indices.contains(row.to), row.from <= row.to else { return [] }
        return Array(words[row.from...row.to])
    }

    private var fontSize: CGFloat {
        let maxV: CGFloat
        switch row.tier {
        case .hero: maxV = faceSize * 0.345
        case .main: maxV = faceSize * 0.172
        case .small: maxV = faceSize * 0.079
        }
        let k: CGFloat = mood.isCondensed ? 0.50 : 0.62
        let fit = faceSize * 0.94 / max(row.chars * k, 1)
        return max(10, min(maxV, fit))
    }

    var body: some View {
        let rowStart = rowWords.first?.start ?? 0
        let visible = rowStart <= time + 0.08
        HStack(alignment: .firstTextBaseline, spacing: fontSize * 0.26) {
            ForEach(rowWords) { word in
                wordView(word)
            }
        }
        .opacity(visible ? 1 : 0)
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private func wordView(_ word: KineticWord) -> some View {
        let text = kineticShown(word.text, mood: mood, indic: word.isIndic)
        let isHero = word.id == hero
        let visible = word.start <= time + 0.08
        let u = min(1, max(0, (time - word.start + 0.08) / 0.16))
        let scale = 0.8 + 0.2 * CGFloat(u)
        let rotation = -14.0 * (1 - u)
        let offsetY = fontSize * 0.35 * CGFloat(1 - u)
        if isHero {
            OutlinedText(
                text: text,
                font: mood.font(size: fontSize, heavy: true),
                color: accent,
                lineWidth: max(1, fontSize * 0.035)
            )
            .scaleEffect(scale)
            .rotationEffect(.degrees(rotation))
            .offset(y: offsetY)
            .opacity(visible ? 0.4 + 0.6 * u : 0)
            .padding(.horizontal, fontSize * 0.06)
        } else if word.isIndic || text.count <= 1 || KineticTimeline.isShapedScript(word.text) {
            Text(text)
                .font(mood.font(size: fontSize, heavy: row.heavy || row.tier == .main))
                .kerning(row.tier == .small ? fontSize * 0.06 : 0)
                .foregroundStyle(row.tier == .small ? ink.opacity(0.75) : ink)
                .shadow(color: ink.opacity(0.28), radius: fontSize * 0.35)
                .fixedSize()
                .scaleEffect(scale)
                .rotationEffect(.degrees(rotation))
                .offset(y: offsetY)
                .opacity(visible ? 0.4 + 0.6 * u : 0)
        } else {
            let letters = Array(text)
            HStack(spacing: 0) {
                ForEach(letters.indices, id: \.self) { index in
                    letterView(
                        String(letters[index]),
                        index: index,
                        word: word,
                        fontSize: fontSize,
                        visible: visible
                    )
                }
            }
            .fixedSize()
        }
    }

    private func letterView(
        _ letter: String,
        index: Int,
        word: KineticWord,
        fontSize: CGFloat,
        visible: Bool
    ) -> some View {
        let delay = Double(index) * 0.028
        let local = min(1, max(0, (time - word.start + 0.08 - delay) / 0.16))
        let scale = 0.8 + 0.2 * CGFloat(local)
        let rotation = -14.0 * (1 - local)
        let offsetY = fontSize * 0.35 * CGFloat(1 - local)
        return Text(letter)
            .font(mood.font(size: fontSize, heavy: row.heavy || row.tier == .main))
            .kerning(row.tier == .small ? fontSize * 0.06 : 0)
            .foregroundStyle(row.tier == .small ? ink.opacity(0.75) : ink)
            .shadow(color: ink.opacity(0.28), radius: fontSize * 0.35)
            .fixedSize()
            .scaleEffect(scale)
            .rotationEffect(.degrees(rotation))
            .offset(y: offsetY)
            .opacity(visible ? 0.4 + 0.6 * local : 0)
    }
}
