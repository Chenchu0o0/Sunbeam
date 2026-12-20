import SwiftUI

/// 1:1 复刻 Sharkode 暖纸 + 漆黑美学常量
enum Station {
    static let paper = Color(red: 0.973, green: 0.969, blue: 0.953) // #F8F7F3
    static let ink = Color(white: 0.105)                           // #1B1B1B
    static let lacquer = Color(white: 10.0 / 255.0)                // #0A0A0A
    static let cancelRed = Color(red: 0.38, green: 0.09, blue: 0.12) // #61171F
    static let danger = Color(red: 0.80, green: 0.20, blue: 0.18)  // #CC332E
    static let online = Color(red: 0.204, green: 0.780, blue: 0.349) // #34C759
    static let focusSage = Color(red: 0.310, green: 0.349, blue: 0.310) // #4F594F
}

/// 图标 A：白底黑「几何晴束」原生 SwiftUI 矢量标
struct SunbeamBrandMark: View {
    var size: CGFloat = 29

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .stroke(Station.ink.opacity(0.14), lineWidth: 0.6)
                )
            Canvas { ctx, sz in
                let w = sz.width
                let h = sz.height
                let ink = Color(red: 0.05, green: 0.05, blue: 0.06)

                // 右下圆角窗口轮廓
                let box = CGRect(x: w * 0.39, y: h * 0.41, width: w * 0.41, height: h * 0.35)
                let boxPath = Path(roundedRect: box, cornerRadius: w * 0.085)
                ctx.stroke(boxPath, with: .color(ink), lineWidth: w * 0.068)

                // 左上切入窗口的几何光束
                var beam = Path()
                beam.move(to: CGPoint(x: w * 0.24, y: h * 0.24))
                beam.addLine(to: CGPoint(x: w * 0.69, y: h * 0.47))
                beam.addLine(to: CGPoint(x: w * 0.47, y: h * 0.69))
                beam.closeSubpath()
                ctx.fill(
                    beam,
                    with: .linearGradient(
                        Gradient(colors: [
                            ink,
                            Color(white: 0.20),
                            Color(white: 0.56),
                        ]),
                        startPoint: CGPoint(x: w * 0.24, y: h * 0.24),
                        endPoint: CGPoint(x: w * 0.69, y: h * 0.69)
                    )
                )

                // 左上信标原点
                let r = w * 0.082
                let dot = Path(ellipseIn: CGRect(x: w * 0.24 - r, y: h * 0.24 - r, width: r * 2, height: r * 2))
                ctx.fill(dot, with: .color(ink))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StationWordmark: View {
    var body: some View {
        HStack(alignment: .center, spacing: 7) {
            SunbeamBrandMark(size: 29)
            Text("Sunbeam")
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .tracking(-0.45)
                .foregroundStyle(Station.ink)
        }
        .accessibilityLabel("Sunbeam")
    }
}

struct StationKey: ButtonStyle {
    var primary = false
    var compact = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(compact ? .subheadline : .headline, weight: .medium))
            .foregroundStyle(primary ? .white : Station.ink)
            .padding(.horizontal, compact ? 12 : 21)
            .frame(minHeight: compact ? 40 : 50)
            .background(primary ? Station.lacquer : Color.black.opacity(0.055), in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.74 : 1) : 0.4)
    }
}
