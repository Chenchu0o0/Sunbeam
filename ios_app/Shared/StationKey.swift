import SwiftUI

/// 原生 iOS 暖纸 + 墨黑极简设计常量（1:1 对齐 Sharkode）
enum Station {
    static let paper = Color(red: 0.973, green: 0.969, blue: 0.953) // #F8F7F3
    static let ink = Color(white: 0.105)                           // #1B1B1B
    static let lacquer = Color(white: 10.0 / 255.0)                // #0A0A0A
    static let cancelRed = Color(red: 0.38, green: 0.09, blue: 0.12) // #61171F
    static let danger = Color(red: 0.80, green: 0.20, blue: 0.18)  // #CC332E
    static let online = Color(red: 0.204, green: 0.780, blue: 0.349) // #34C759
}

/// 白底纯黑极简高级风 Sunbeam 品牌标（与桌面 AppIcon 完全一致：三道 -30° 圆角斜切光束）
struct SunbeamBrandMark: View {
    var size: CGFloat = 29

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .fill(Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                        .stroke(Station.ink.opacity(0.12), lineWidth: 0.6)
                )

            VStack(spacing: size * 0.125) {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Capsule()
                        .fill(Color(white: 0.06))
                        .frame(width: size * 0.42, height: size * 0.115)
                }
                .frame(width: size * 0.56)

                Capsule()
                    .fill(Color(white: 0.06))
                    .frame(width: size * 0.56, height: size * 0.125)

                HStack(spacing: 0) {
                    Capsule()
                        .fill(Color(white: 0.06))
                        .frame(width: size * 0.42, height: size * 0.115)
                    Spacer(minLength: 0)
                }
                .frame(width: size * 0.56)
            }
            .rotationEffect(.degrees(-30))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StationWordmark: View {
    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            SunbeamBrandMark(size: 28)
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
