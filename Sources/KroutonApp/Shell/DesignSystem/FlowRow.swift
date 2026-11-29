import SwiftUI

// MARK: - Flow Row

/// Lays its subviews out left to right, like an `HStack`, and starts a new line when the next
/// one doesn't fit, so a row of controls wraps instead of running past the column's edge.
///
/// Each subview gets its ideal size, capped at the row's width (a long label then wraps inside
/// its own line), and lines are left-aligned. Don't put a `Spacer` or a `Divider` in a flow row
/// (use `FlowRowSeparator`): neither has a width of its own to give.
struct FlowRow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 6

    private struct Line {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(maxWidth: proposal.width, subviews: subviews)
        // Like an HStack ending in a Spacer, it takes the width it is offered (so a background
        // spans the row); asked for its ideal size, it is as wide as its longest line.
        let longest = lines.map(\.width).max() ?? 0
        let width = proposal.width.map { $0.isFinite ? max($0, 0) : longest } ?? longest
        let height = lines.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, lines.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in arrange(maxWidth: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for item in line.items {
                let origin = CGPoint(x: x, y: y + (line.height - item.size.height) / 2)
                subviews[item.index].place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private func arrange(maxWidth: CGFloat?, subviews: Subviews) -> [Line] {
        let limit: CGFloat = {
            guard let maxWidth, maxWidth.isFinite else { return .infinity }
            return max(0, maxWidth)
        }()
        var lines: [Line] = []
        var current = Line()
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            if size.width > limit {
                size = subviews[index].sizeThatFits(ProposedViewSize(width: limit, height: nil))
                size.width = min(size.width, limit)
            }
            if !current.items.isEmpty && current.width + spacing + size.width > limit {
                lines.append(current)
                current = Line()
            }
            current.width += (current.items.isEmpty ? 0 : spacing) + size.width
            current.height = max(current.height, size.height)
            current.items.append((index: index, size: size))
        }
        if !current.items.isEmpty { lines.append(current) }
        return lines
    }
}

// MARK: - Flow Row Separator

/// A short vertical rule between groups of controls. Use it in a `FlowRow` instead of a
/// `Divider`, which takes its direction from a stack and has none in a custom layout.
struct FlowRowSeparator: View {
    var height: CGFloat = 14

    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.15))
            .frame(width: 1, height: height)
    }
}
