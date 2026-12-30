import SwiftUI

/// 앱 아이콘과 같은 주머니. 앱 화면과 위젯이 함께 쓴다.
struct PocketMark: View {
    var size: CGFloat = 64
    var body: some View {
        ZStack {
            card(Theme.accent.opacity(0.55), tilt: -9).offset(x: -size * 0.13, y: -size * 0.13)
            card(Theme.paper, tilt: 7).offset(x: size * 0.08, y: -size * 0.16)
            PocketFront().fill(LinearGradient(colors: [Theme.pocketTop, Theme.accent], startPoint: .top, endPoint: .bottom))
                .overlay { PocketSeam().stroke(Theme.seam, style: StrokeStyle(lineWidth: size * 0.032, lineCap: .round, dash: [size * 0.062, size * 0.08])) }
                .shadow(color: .black.opacity(0.14), radius: size * 0.03, y: -size * 0.01)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
    private func card(_ fill: Color, tilt: Double) -> some View {
        RoundedRectangle(cornerRadius: size * 0.08, style: .continuous).fill(fill)
            .overlay { RoundedRectangle(cornerRadius: size * 0.08, style: .continuous).strokeBorder(Theme.text.opacity(0.1), lineWidth: 1) }
            .frame(width: size * 0.44, height: size * 0.58).rotationEffect(.degrees(tilt))
    }
}

/// 입구가 아래로 늘어지고 바닥이 평평한 주머니 앞판.
struct PocketFront: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        return Path { b in
            b.move(to: p(0.08, 0.46))
            b.addCurve(to: p(0.92, 0.46), control1: p(0.34, 0.66), control2: p(0.66, 0.66))
            b.addArc(tangent1End: p(0.92, 0.96), tangent2End: p(0.5, 0.96), radius: r.width * 0.24)
            b.addArc(tangent1End: p(0.08, 0.96), tangent2End: p(0.08, 0.46), radius: r.width * 0.24)
            b.closeSubpath()
        }
        .strokedOutward(r.width * 0.05)
    }
}
struct PocketSeam: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        return Path { b in b.move(to: p(0.13, 0.57)); b.addCurve(to: p(0.87, 0.57), control1: p(0.36, 0.745), control2: p(0.64, 0.745)) }
    }
}
private extension Path {
    /// 모서리가 둥글어지도록 둘레를 조금 불린다.
    func strokedOutward(_ w: CGFloat) -> Path { union(strokedPath(StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))) }
}
