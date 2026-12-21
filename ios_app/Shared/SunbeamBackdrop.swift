import SwiftUI

/// Sunbeam 精密极淡点阵背景（14pt 间距 1px 微点，顶部柔和渐隐）
struct SunbeamBackdrop: View {
    @Environment(\.displayScale) private var scale

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let spacing: CGFloat = 14
            let pixel = 1 / max(1, scale)
            let dotDiameter = max(1.0, pixel * 1.4)
            let fadeHeight: CGFloat = 90

            let cols = Int(ceil(size.width / spacing))
            let rows = Int(ceil(size.height / spacing))

            for row in 0...rows {
                let y = CGFloat(row) * spacing + spacing * 0.5
                guard y < size.height else { break }
                let alphaFactor = min(1.0, max(0.0, y / fadeHeight))
                let alpha = 0.045 * Double(alphaFactor)
                guard alpha > 0.002 else { continue }

                var rowPath = Path()
                for col in 0...cols {
                    let x = CGFloat(col) * spacing + spacing * 0.5
                    guard x < size.width else { break }
                    let rect = CGRect(
                        x: x - dotDiameter * 0.5,
                        y: y - dotDiameter * 0.5,
                        width: dotDiameter,
                        height: dotDiameter
                    )
                    rowPath.addEllipse(in: rect)
                }
                context.fill(rowPath, with: .color(.black.opacity(alpha)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
