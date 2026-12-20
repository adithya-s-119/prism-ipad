import SwiftUI

extension View {
    /// Makes a NavigationStack's hosting view transparent so Prism's theme background, drawn
    /// behind the stack, shows through. A standalone NavigationStack otherwise paints the
    /// opaque system background (plain black in dark mode), which hid the gradient in the
    /// top-menu layout. Apply to each screen's root content and to pushed destinations.
    @ViewBuilder
    func prismNavigationBackgroundClear() -> some View {
        if #available(iOS 18.0, *) {
            containerBackground(.clear, for: .navigation)
        } else {
            background(PrismBackground())
        }
    }
}
