import SwiftUI

/// A crew member's round avatar with two-letter initials. Grey when `muted` (the member was removed):
/// grey says "history", not "someone you can talk to".
struct CrewAvatar: View {
    let name: String
    let style: CrewStyle
    var size: CGFloat = 36
    var muted = false

    var body: some View {
        Text(crewInitials(name))
            .font(.system(size: size * 0.38, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(muted ? Palette.textMeta : style.color))
            .accessibilityHidden(true)
    }
}

/// A small pill naming a crew member, tinted in its color. A removed member reads "<Name> (removed)"
/// in grey: the history stays attributable without implying they are still around.
struct CrewTag: View {
    let name: String
    let style: CrewStyle
    var removed = false

    var body: some View {
        HStack(spacing: 5) {
            if !removed { Circle().fill(style.color).frame(width: 6, height: 6) }
            Text(crewLabel(crewDisplayName(name), removed: removed))
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(removed ? Palette.textMeta : style.ink)
        .padding(.horizontal, 8).padding(.vertical, 2)
        .background(Capsule().fill(removed ? Color.white.opacity(0.5) : style.tint))
    }
}

/// A selectable crew pill (filters, pickers). Selected = solid crew color.
struct CrewPill: View {
    let name: String
    let style: CrewStyle
    let selected: Bool
    var showAvatar = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if showAvatar {
                    Text(crewInitials(name))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(selected ? Color.white.opacity(0.25) : style.color))
                } else {
                    Circle().fill(selected ? Color.white : style.color).frame(width: 8, height: 8)
                }
                Text(crewDisplayName(name))
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(selected ? .white : style.ink)
            .padding(.leading, showAvatar ? 6 : 12).padding(.trailing, 14)
            .frame(height: showAvatar ? 36 : 32)
            .background(Capsule().fill(selected ? style.solid : style.tint))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The neutral "All" pill that leads a row of crew pills.
struct AllPill: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(selected ? Palette.onAccent : Palette.textSecondary)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(Capsule().fill(selected ? Palette.accent : Palette.chip))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// An uppercase list section label in the iOS grouped style.
struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.sectionLabel)
            .tracking(0.4)
            .foregroundStyle(Palette.textSecondary)
    }
}

/// A one-line red error message.
struct ErrorLine: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(SeverityStyle.of("urgent").ink)
    }
}

/// The Gaca mark (gaca/branding). Wings up: something is happening or just happened;
/// level: neutral; down: nothing needs you right now. Errors keep an SF Symbol instead.
enum BrandMark: String {
    case inFlight = "Mark-in-flight"
    case wingsHigh = "Mark-wings-high"
    case wingsLevel = "Mark-wings-level"
    case wingsDown = "Mark-wings-down"

    func image(width: CGFloat) -> some View {
        Image(rawValue).resizable().scaledToFit().frame(width: width).accessibilityHidden(true)
    }
}

/// A centered empty / failed state for a whole screen.
struct EmptyState: View {
    var mark: BrandMark? = nil
    var systemImage: String? = nil
    let title: String
    var message: String? = nil

    var body: some View {
        VStack(spacing: 10) {
            if let mark {
                mark.image(width: 120).padding(.bottom, 6)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 60, height: 60)
                    .background(Circle().fill(Palette.suggest))
            }
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.textPrimary)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

/// The gear button every tab carries in its toolbar.
struct SettingsButton: View {
    var body: some View {
        NavigationLink(value: Route.settings) {
            Image(systemName: "gearshape")
        }
        .accessibilityLabel("Settings")
    }
}

extension View {
    /// The shared page look: slate-tinted background behind lists and scroll views.
    func gacaPage() -> some View {
        scrollContentBackground(.hidden)
            .background(Palette.page)
    }
}

/// Short relative times like the Android app: "now", "5m", "3h", "2d", then a date.
enum RelativeTime {
    static func short(_ date: Date, now: Date = .now) -> String {
        let s = max(0, now.timeIntervalSince(date))
        if s < 60 { return "now" }
        if s < 3600 { return "\(Int(s / 60))m" }
        if s < 86400 { return "\(Int(s / 3600))h" }
        if s < 7 * 86400 { return "\(Int(s / 86400))d" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "just now", "5m ago", … for a sentence.
    static func ago(_ date: Date, now: Date = .now) -> String {
        let s = short(date, now: now)
        if s == "now" { return "just now" }
        return s.last?.isNumber == false && s.first?.isNumber == true ? "\(s) ago" : s
    }
}

/// Lays its children out left to right and wraps onto new lines (Compose's FlowRow). Each child keeps its own size.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: min(width, proposal.width ?? width), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.init(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .init(width: min(size.width, bounds.width), height: size.height))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.init(width: width, height: nil))
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if !row.items.isEmpty && needed > width {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
