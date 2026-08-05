import Foundation
import SwiftUI
import MapKit
import SwiftData
import SwiftUI

/// Centralizes minor-unit formatting so every budget surface uses the same
/// currency conversion and locale-aware formatter.
extension Int64 {
    func formattedCurrency(code: String) -> String {
        // Stored values are cents/minor units; formatting is the only place that
        // converts them back to a user-facing decimal amount.
        let amount = (Decimal(string: String(self)) ?? 0) / Decimal(100)
        return amount.formatted(.currency(code: code))
    }
}

extension View {
    /// Uses iOS 26 glass when available and a material/stroke fallback on the
    /// app's older deployment target.
    @ViewBuilder
    func voyaraGlass(cornerRadius: CGFloat = 22, tint: Color? = nil, interactive: Bool = false) -> some View {
        // The modifier contains the OS availability boundary in one place so
        // feature views do not need deployment checks of their own.
        if #available(iOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint).interactive(interactive), in: RoundedRectangle(cornerRadius: cornerRadius))
            } else {
                self.glassEffect(.regular.interactive(interactive), in: RoundedRectangle(cornerRadius: cornerRadius))
            }
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(.white.opacity(0.25), lineWidth: 0.7)
                }
        }
    }

    @ViewBuilder
    func voyaraProminentButtonStyle() -> some View {
        // Keep the semantic emphasis consistent across OS versions.
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    func voyaraGlassButtonStyle() -> some View {
        // Secondary actions use the same availability boundary as cards.
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}
