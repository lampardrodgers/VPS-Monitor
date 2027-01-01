import Foundation

/// Decides how many VPS rows a home-screen widget shows, from the space it really has and the
/// number of VPS available. Picks the roomiest row style that fits everything, and falls back to
/// the densest one when not everything can fit.
public struct WidgetLayoutPlan: Hashable, Sendable {
    public enum RowStyle: Hashable, Sendable {
        /// Name, quota and percentage on one line, bar below. Needs the full widget width.
        case regular
        /// Name and percentage, bar, then quota on its own line. Fits half the width.
        case detailed
        /// Name and percentage, then bar.
        case compact

        public var height: Double {
            switch self {
            case .regular: 21
            case .detailed: 32
            case .compact: 19
            }
        }

        var minimumSpacing: Double {
            switch self {
            case .regular: 6
            case .detailed: 5
            case .compact: 4
            }
        }
    }

    public enum Size: Hashable, Sendable {
        case small
        case medium
        case large

        fileprivate var candidates: [(RowStyle, Int)] {
            switch self {
            case .small: [(.detailed, 1), (.compact, 1)]
            case .medium: [(.regular, 1), (.detailed, 2), (.compact, 2)]
            case .large: [(.regular, 1), (.detailed, 2), (.compact, 2)]
            }
        }
    }

    public let rowStyle: RowStyle
    public let columns: Int
    public let rowsPerColumn: Int
    public let visibleCount: Int
    public let hiddenCount: Int
    public let rowSpacing: Double

    public init(size: Size, listHeight: Double, itemCount: Int) {
        let count = max(0, itemCount)
        var chosen: (style: RowStyle, columns: Int, rows: Int)?
        for (style, columns) in size.candidates {
            let spacing = style.minimumSpacing
            let rows = max(1, Int((max(0, listHeight) + spacing) / (style.height + spacing)))
            chosen = (style, columns, rows)
            if rows * columns >= count { break }
        }
        let plan = chosen ?? (.compact, 1, 1)
        let visible = min(count, plan.rows * plan.columns)
        let usedRows = Int((Double(visible) / Double(plan.columns)).rounded(.up))

        rowStyle = plan.style
        columns = plan.columns
        rowsPerColumn = usedRows
        visibleCount = visible
        hiddenCount = count - visible
        if usedRows > 1 {
            let free = listHeight - Double(usedRows) * plan.style.height
            rowSpacing = min(16, max(plan.style.minimumSpacing, free / Double(usedRows - 1)))
        } else {
            rowSpacing = plan.style.minimumSpacing
        }
    }
}
