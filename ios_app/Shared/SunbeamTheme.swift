import SwiftUI

/// Sunbeam 极简设计系统：冷调宣雪白 × 哑光石墨黑
enum SunbeamTheme {
    static let canvas = Color(red: 0.961, green: 0.965, blue: 0.969)      // #F5F6F7 冷调宣雪白
    static let surface = Color.white                                      // #FFFFFF 纯白浮层
    static let ink = Color(red: 0.067, green: 0.075, blue: 0.082)         // #111315 主石墨墨色
    static let graphite = Color(red: 0.094, green: 0.102, blue: 0.114)    // #181A1D 哑光石墨黑
    static let secondary = Color(red: 0.420, green: 0.447, blue: 0.502)   // #6B7280 钛灰次级文本
    static let hairline = Color.black.opacity(0.085)                      // 0.5pt 发丝描边
    static let subtleFill = Color.black.opacity(0.045)                    // 柔和浅灰底
    static let online = Color(red: 0.133, green: 0.773, blue: 0.369)      // #22C55E 克制在线绿
    static let danger = Color(red: 0.725, green: 0.110, blue: 0.110)      // #B91C1C 深红告警
    static let cancelSurface = Color(red: 0.34, green: 0.09, blue: 0.11)  // 上滑取消深绛红
}

/// Sunbeam 品牌标：白底三道 -30° 圆角斜切光束（保持静止干净）
struct SunbeamBrandMark: View {
    var size: CGFloat = 29
    var elevated: Bool = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(SunbeamTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                )

            VStack(spacing: size * 0.125) {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Capsule()
                        .fill(SunbeamTheme.ink)
                        .frame(width: size * 0.42, height: size * 0.115)
                }
                .frame(width: size * 0.56)

                Capsule()
                    .fill(SunbeamTheme.ink)
                    .frame(width: size * 0.56, height: size * 0.125)

                HStack(spacing: 0) {
                    Capsule()
                        .fill(SunbeamTheme.ink)
                        .frame(width: size * 0.42, height: size * 0.115)
                    Spacer(minLength: 0)
                }
                .frame(width: size * 0.56)
            }
            .rotationEffect(.degrees(-30))
        }
        .frame(width: size, height: size)
        .shadow(
            color: elevated ? Color.black.opacity(0.06) : .clear,
            radius: elevated ? 14 : 0,
            x: 0,
            y: elevated ? 6 : 0
        )
        .accessibilityHidden(true)
    }
}

/// Sunbeam 品牌字标（可选左侧标志，英文字母笔画内柔和光影扫过）
struct SunbeamWordmark: View {
    var showMark: Bool = true
    var fontSize: CGFloat = 18.5
    var animatedShimmer: Bool = true

    private var wordText: some View {
        Text("Sunbeam")
            .font(.system(size: fontSize, weight: .semibold, design: .rounded))
            .tracking(-0.35)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .fixedSize(horizontal: true, vertical: false)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if showMark {
                SunbeamBrandMark(size: 28)
            }

            if animatedShimmer {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                    let period = 3.4
                    let active = 1.15
                    let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
                    let raw = t < active ? (t / active) : 1.0
                    let eased = raw * raw * (3.0 - 2.0 * raw)
                    let progress = -1.2 + eased * 2.4
                    let bandOpacity = t < active ? 1.0 : 0.0

                    wordText
                        .foregroundStyle(SunbeamTheme.ink)
                        .overlay(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: Color.white.opacity(0.75), location: 0.42),
                                    .init(color: Color.white.opacity(0.88), location: 0.5),
                                    .init(color: Color.white.opacity(0.75), location: 0.58),
                                    .init(color: .clear, location: 1.0),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: fontSize * 2.4, height: fontSize * 2.2)
                            .rotationEffect(.degrees(-25))
                            .offset(x: progress * fontSize * 4.2)
                            .opacity(bandOpacity)
                            .mask(wordText)
                        )
                }
            } else {
                wordText
                    .foregroundStyle(SunbeamTheme.ink)
            }
        }
        .accessibilityLabel("Sunbeam")
    }
}

/// 超椭圆圆角矩形极简按钮样式
struct SunbeamButtonStyle: ButtonStyle {
    var primary = false
    var compact = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let cornerRadius: CGFloat = compact ? 11 : 14
        configuration.label
            .font(.system(compact ? .subheadline : .headline, weight: .medium))
            .foregroundStyle(primary ? .white : SunbeamTheme.ink)
            .padding(.horizontal, compact ? 14 : 20)
            .frame(minHeight: compact ? 40 : 50)
            .background(
                primary ? SunbeamTheme.graphite : SunbeamTheme.subtleFill,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(primary ? Color.clear : SunbeamTheme.hairline, lineWidth: 0.5)
            )
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.42)
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
