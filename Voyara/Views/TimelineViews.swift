import SwiftUI

/// Day-column placement calculated by TripDetailViewModel, kept value-only so
/// the drawing layer does not repeat date-overlap rules.
struct HotelTimelinePlacement {
    let startDay: Int
    let endDay: Int
    let startsAtMidpoint: Bool
    let endsAtMidpoint: Bool
}

/// Converts a responsive container width into stable day columns and seam-aware
/// hotel spans.
struct DayTimelineMetrics {
    // Metrics are calculated once per layout pass and then reused by every hotel
    // bar, avoiding per-row guesses about the available width.
    let dayCount: Int
    let columnWidth: CGFloat
    let spacing: CGFloat = 10
    private let seamInset: CGFloat = 2

    init(containerWidth: CGFloat, dayCount: Int) {
        // Keep columns readable on narrow layouts; the surrounding scroll view
        // provides horizontal space when the minimum is wider than the screen.
        self.dayCount = max(1, dayCount)
        let availableWidth = max(0, containerWidth - CGFloat(self.dayCount - 1) * spacing)
        columnWidth = max(68, availableWidth / CGFloat(self.dayCount))
    }

    var contentWidth: CGFloat {
        // Include inter-column spacing so the horizontal scroll content exactly
        // matches the placement formula below.
        CGFloat(dayCount) * columnWidth + CGFloat(dayCount - 1) * spacing
    }

    func startOffset(for placement: HotelTimelinePlacement) -> CGFloat {
        columnStart(for: placement.startDay)
            + (placement.startsAtMidpoint ? columnWidth / 2 + seamInset : 0)
    }

    func width(for placement: HotelTimelinePlacement) -> CGFloat {
        // Clamp stale model indexes so a date edit cannot produce negative or
        // off-canvas geometry during the next SwiftUI render.
        let startDay = min(max(0, placement.startDay), dayCount - 1)
        let endDay = min(max(startDay, placement.endDay), dayCount - 1)
        let start = columnStart(for: startDay)
            + (placement.startsAtMidpoint ? columnWidth / 2 + seamInset : 0)
        let end = columnStart(for: endDay) + columnWidth
            - (placement.endsAtMidpoint ? columnWidth / 2 + seamInset : 0)
        return max(1, end - start)
    }

    private func columnStart(for dayIndex: Int) -> CGFloat {
        CGFloat(min(max(0, dayIndex), dayCount - 1)) * (columnWidth + spacing)
    }
}

struct HotelTimelineBar: View {
    let hotel: HotelStay

    private var tint: Color {
        // Color index is persisted per stay, giving adjacent hotels a stable
        // visual distinction after list reordering.
        [.indigo, .teal, .orange, .pink, .green][hotel.colorIndex % 5]
    }

    var body: some View {
        // The label is intentionally single-line because the bar's width is
        // determined by dates rather than text height.
        Text(hotel.name)
            .font(.subheadline.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .allowsTightening(true)
            .frame(maxWidth: .infinity)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: 18)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(.white.opacity(0.35), lineWidth: 0.8)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(hotel.name)
    }
}
