import SwiftUI

/// One closed line that can be a soft square, a scalloped round or anything in between, so
/// that every change is a morph and never a cut.
struct MorphShape: Shape {
    /// 1 is a square with very round corners, 0 is round.
    var square: Double
    /// How deep the scallops are, as a part of the radius.
    var wave: Double
    var scallops = 9
    /// In turns.
    var turn: Double = 0

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(square, AnimatablePair(wave, turn)) }
        set { (square, wave, turn) = (newValue.first, newValue.second.first, newValue.second.second) }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let steps = 180
        let points = (0..<steps).map { step -> CGPoint in
            let angle = Double(step) / Double(steps) * 2 * .pi
            // A superellipse: |x|^4 + |y|^4 = 1 at the sides of the square.
            let (c, s) = (abs(cos(angle)), abs(sin(angle)))
            let soft = 0.9 / pow(pow(c, 3.6) + pow(s, 3.6), 1 / 3.6)
            let scalloped = 1 - wave + wave * cos(Double(scallops) * (angle - turn * 2 * .pi))
            let edge = radius * (scalloped + (soft - scalloped) * square)
            return CGPoint(x: rect.midX + edge * cos(angle), y: rect.midY + edge * sin(angle))
        }
        // Through the middles, with the points as handles: no corners at any size.
        let middle = { (a: CGPoint, b: CGPoint) in CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        return Path { path in
            path.move(to: middle(points[steps - 1], points[0]))
            for step in 0..<steps {
                path.addQuadCurve(to: middle(points[step], points[(step + 1) % steps]), control: points[step])
            }
            path.closeSubpath()
        }
    }
}

/// The mark of the app: a way that makes one loop and goes on. Traffic that comes back.
struct LoopMark: Shape {
    func path(in rect: CGRect) -> Path {
        // A point on a wheel that is wider than its road. tools/icon.py draws the same.
        let points = (0...120).map { step -> CGPoint in
            let t = -Double.pi * 1.18 + Double(step) / 120 * 2 * .pi * 1.18
            return CGPoint(x: 0.52 * t + 1.25 * sin(t), y: -1.25 * cos(t))
        }
        let (left, right) = (points.map(\.x).min()!, points.map(\.x).max()!)
        let (top, bottom) = (points.map(\.y).min()!, points.map(\.y).max()!)
        let scale = min(rect.width / (right - left), rect.height / (bottom - top))
        return Path { path in
            path.addLines(points.map {
                CGPoint(x: rect.midX + ($0.x - (left + right) / 2) * scale, y: rect.midY + ($0.y - (top + bottom) / 2) * scale)
            })
        }
    }
}
