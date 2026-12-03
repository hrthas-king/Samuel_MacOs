import SwiftUI

func chartSegment(_ a: CGPoint, _ b: CGPoint) -> Path {
    var path = Path()
    path.move(to: a)
    path.addLine(to: b)
    return path
}

func chartDot(_ ctx: GraphicsContext, _ p: CGPoint, radius: CGFloat, _ color: Color) {
    ctx.fill(Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius)),
             with: .color(color))
}

struct BookChartAxis {
    let low: Double
    let high: Double
    let count: Int
    let left: CGFloat
    let right: CGFloat
    let top: CGFloat
    let bottom: CGFloat

    init?(values: [Double], count: Int, includeZero: Bool, left: CGFloat = 80, right: CGFloat = 12, top: CGFloat = 10, bottom: CGFloat = 22, minPad: Double = 100) {
        guard count > 0, var lo = values.min(), var hi = values.max() else { return nil }
        if includeZero {
            lo = min(0, lo)
            hi = max(0, hi)
        }
        if lo == hi {
            let pad = max(minPad, abs(lo) * 0.03)
            hi += pad
            if !includeZero || lo != 0 {
                lo -= pad
            }
        }
        self.low = lo
        self.high = hi
        self.count = count
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
    }

    func x(_ index: Int, width: CGFloat) -> CGFloat {
        let w = width - left - right
        return left + w * CGFloat(index) / CGFloat(max(1, count - 1))
    }

    func y(_ value: Double, height: CGFloat) -> CGFloat {
        let h = height - top - bottom
        return top + h * CGFloat((high - value) / (high - low))
    }

    static func nearest(px: CGFloat, width: CGFloat, count: Int, left: CGFloat = 80, right: CGFloat = 12) -> Int? {
        guard count > 0, width > left + right, px >= left, px <= width - right else { return nil }
        return Int(((px - left) / (width - left - right) * CGFloat(max(0, count - 1))).rounded())
    }

    static func xTickIndices(count: Int) -> [Int] {
        guard count > 0 else { return [] }
        if count == 12 {
            return [0, 3, 6, 9, 11]
        }
        return Array(Set([0, count / 3, (2 * count) / 3, count - 1])).sorted()
    }
}
