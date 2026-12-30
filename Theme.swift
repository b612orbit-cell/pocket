import SwiftUI

// MARK: - 색

enum Theme {
    static let background = dynamic(0xF6F5FA, 0x15131E)
    static let text = dynamic(0x1B1924, 0xF1EFF8)
    static let dim = dynamic(0x64606F, 0xA39EB4)
    static let surface = dynamic(0xFFFFFF, 0x221F2D)
    static let line = dynamic(0xE1DFE8, 0x34303F)
    /// 채우는 색. 위에는 항상 ink를 올린다.
    static let accent = dynamic(0xB9A5FF, 0xB9A5FF)
    static let ink = Color(nsColor: rgb(0x1A1036))
    /// 글자나 테두리로 쓰는 강조색. 밝은 배경에서도 읽히도록 더 진하다.
    static let accentText = dynamic(0x5B3CC4, 0xC6B6FF)
    /// 유리 위에 까는 바탕. 밝을 때는 뒤가 비치면 탁해져서 거의 불투명하게 한다.
    static let panel = dynamic(0xF6F5FA, 0x15131E, 0.94, 0.8)
    /// 고른 줄과 작은 이름표의 바탕.
    static let tint = dynamic(0xB9A5FF, 0xB9A5FF, 0.24, 0.2)
    static let shadow = dynamic(0x1B1924, 0x000000, 0.16, 0.28)
    static let danger = dynamic(0xB3261E, 0xFF8A80)

    // 주머니 그림과 위젯
    static let paper = dynamic(0xFFFFFF, 0xF4F1FF)
    static let pocketTop = dynamic(0xDDD4FF, 0xD3C7FF)
    static let seam = Color(nsColor: rgb(0x6A50C8))
    static let widgetTop = dynamic(0xE9E3FF, 0x2A2440)

    private static func rgb(_ v: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    private static func dynamic(_ light: Int, _ dark: Int, _ lightAlpha: CGFloat = 1, _ darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark).withAlphaComponent(darkAlpha) : rgb(light).withAlphaComponent(lightAlpha) })
    }
}

/// 모양 바깥에만 지는 그림자. 비치는 바탕에 그냥 그림자를 주면 안쪽 버튼 둘레까지 얼룩진다.
struct OuterShadow<S: Shape>: View {
    let shape: S
    let radius: CGFloat, y: CGFloat
    var body: some View {
        shape.fill(.black).shadow(color: Theme.shadow, radius: radius, y: y)
            .mask {
                Rectangle().padding(-radius * 3 - y)
                    .overlay { shape.fill(.black).blendMode(.destinationOut) }
                    .compositingGroup()
            }
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// 창이 뒤에 있어도 켜진 색을 잃지 않는 스위치.
struct PocketSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) { configuration.label }
            Spacer(minLength: 0)
            Button { withAnimation(.snappy(duration: 0.18)) { configuration.isOn.toggle() } } label: {
                Capsule().fill(configuration.isOn ? Theme.accent : Theme.text.opacity(0.2))
                    .frame(width: 38, height: 22)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).shadow(color: .black.opacity(0.2), radius: 1.5, y: 0.5).padding(2)
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

/// 몇 가지 중 하나를 고르는 줄. 고른 것은 늘 강조색이다.
struct PocketSegments<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(String, Value)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.1) { name, value in
                let on = value == selection
                Button { withAnimation(.snappy(duration: 0.18)) { selection = value } } label: {
                    Text(name).font(.system(size: 12, weight: on ? .semibold : .medium)).foregroundStyle(on ? Theme.ink : Theme.text)
                        .lineLimit(1).fixedSize().padding(.horizontal, 8).frame(minWidth: 44).frame(height: 22).background(on ? Theme.accent : .clear, in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2).background(Theme.text.opacity(0.08), in: Capsule())
        .accessibilityRepresentation { Picker(title, selection: $selection) { ForEach(options, id: \.1) { Text($0.0).tag($0.1) } } }
    }
}
