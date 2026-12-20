import Foundation
import SwiftUI
import WidgetKit

// Runtime bridge for WidgetKit's `_ClockHandRotationEffect`, which drives continuous
// rotation in Home Screen widgets using the same system mechanism as the Clock widget.
// Adapted from ClockHandKit (https://github.com/giljihun/ClockHandKit).
//
// MIT License
//
// Copyright (c) 2026 GIL
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

/// JSON payload matching WidgetKit's private `_ClockHandRotationEffect` Codable format.
private struct PrismClockHandPayload: Encodable {
    let period: TimeInterval
    let timeZone: TimeZone
    let anchor: UnitPoint

    private enum CodingKeys: String, CodingKey {
        case period
        case timeZone
        case anchor
        case honorIdealizedDate
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(period, forKey: .period)
        try container.encode(timeZone, forKey: .timeZone)
        try container.encode(false, forKey: .honorIdealizedDate)
        var anchorContainer = container.nestedUnkeyedContainer(forKey: .anchor)
        try anchorContainer.encode(Double(anchor.x))
        try anchorContainer.encode(Double(anchor.y))
    }
}

/// Looks up `WidgetKit._ClockHandRotationEffect` at runtime and applies it as a modifier.
/// Falls back to the unchanged view if the private type is unavailable.
private func prismApplyClockHand<V: View>(
    to view: V,
    period: TimeInterval,
    timeZone: TimeZone,
    anchor: UnitPoint
) -> AnyView {
    guard let clockHandType = _typeByName("9WidgetKit24_ClockHandRotationEffectV"),
          let decodableType = clockHandType as? any Decodable.Type else {
        return AnyView(view)
    }
    let payload = PrismClockHandPayload(period: period, timeZone: timeZone, anchor: anchor)
    guard let data = try? JSONEncoder().encode(payload),
          let decoded = try? JSONDecoder().decode(decodableType, from: data),
          let modifier = decoded as? any ViewModifier else {
        return AnyView(view)
    }
    return AnyView(prismOpenModifier(view, modifier: modifier))
}

private func prismOpenModifier<V: View, M: ViewModifier>(_ view: V, modifier: M) -> some View {
    view.modifier(modifier)
}

extension View {
    /// Rotates the view continuously at `period` seconds per revolution while `active` is true.
    @ViewBuilder
    func prismVinylSpin(active: Bool, period: TimeInterval = 8) -> some View {
        if active {
            prismApplyClockHand(to: self, period: period, timeZone: .gmt, anchor: .center)
        } else {
            self
        }
    }
}
