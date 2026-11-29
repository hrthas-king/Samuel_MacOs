import CoreGraphics
import Foundation

@main
enum BookkeepingChartTests {
    static func main() {
        // Empty period yields nil axis
        precondition(BookChartAxis(values: [], count: 31, includeZero: true) == nil)
        precondition(BookChartAxis(values: [100], count: 0, includeZero: true) == nil)

        // Negative net balance with includeZero expands [min, max] symmetrically across zero
        guard let negAxis = BookChartAxis(values: [-80_000, 0, 20_000], count: 12, includeZero: true) else {
            preconditionFailure("Expected non-nil negative axis")
        }
        precondition(negAxis.low == -80_000 && negAxis.high == 20_000)
        precondition(negAxis.y(20_000, height: 145) == 10)
        precondition(abs(negAxis.y(0, height: 145) - (10 + 113 * 0.2)) < 1e-6)
        precondition(negAxis.y(-80_000, height: 145) == 123)

        // All-zero covered month pads upward cleanly while keeping baseline at 0
        guard let zeroAxis = BookChartAxis(values: [0, 0, 0], count: 29, includeZero: true) else {
            preconditionFailure("Expected non-nil zero axis")
        }
        precondition(zeroAxis.low == 0 && zeroAxis.high == 100)

        // Constant negative cash balance (includeZero = false) centers vertically with padding
        guard let flatNegAxis = BookChartAxis(values: [-30_000, -30_000], count: 12, includeZero: false) else {
            preconditionFailure("Expected non-nil flat negative cash axis")
        }
        precondition(flatNegAxis.low < -30_000 && flatNegAxis.high > -30_000)

        // Nearest point hit-testing across leap-year February (29 days) and 12 months
        let width: CGFloat = 600 // drawable width = 600 - 80 - 12 = 508
        precondition(BookChartAxis.nearest(px: 79, width: width, count: 29) == nil)
        precondition(BookChartAxis.nearest(px: 589, width: width, count: 29) == nil)
        precondition(BookChartAxis.nearest(px: 80, width: width, count: 29) == 0)
        precondition(BookChartAxis.nearest(px: 588, width: width, count: 29) == 28)
        precondition(BookChartAxis.xTickIndices(count: 12) == [0, 3, 6, 9, 11])
        precondition(BookChartAxis.xTickIndices(count: 29).last == 28)
    }
}
