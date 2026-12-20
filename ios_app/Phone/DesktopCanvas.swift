import SwiftUI

/// 1:1 复刻 Sharkode `DesktopCanvas` + `EdgeFrost` 柔边扩色 + 40pt 拖拽把柄 + 5 行软键盘 `ManualGlassPad`
struct DesktopCanvasStage: View {
    @ObservedObject var model: SunbeamModel
    @Binding var manualPadOpen: Bool
    @Binding var fullscreen: Bool
    let onOpenPhoneInput: () -> Void

    @State private var viewportRatio: CGFloat = 0.56
    @State private var zoomScale: CGFloat = 1.0
    @State private var lastZoom: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPan: CGSize = .zero
    @State private var ripplePoint: CGPoint?
    @State private var dragLocked = false

    var body: some View {
        if fullscreen {
            ZStack(alignment: .bottomTrailing) {
                canvasView(isFullscreen: true)
                    .ignoresSafeArea()

                VStack(spacing: 10) {
                    Button {
                        withAnimation(.spring(duration: 0.35)) { manualPadOpen.toggle() }
                    } label: {
                        Image(systemName: "keyboard")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(manualPadOpen ? .black : .white)
                            .frame(width: 48, height: 48)
                            .background(manualPadOpen ? AnyShapeStyle(Color.white) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                    }
                    Button {
                        withAnimation(.spring(duration: 0.35)) { fullscreen = false }
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
                .padding(14)
            }
        } else {
            GeometryReader { geo in
                let totalH = max(0, geo.size.height)
                let handleH: CGFloat = 40
                let minCanvas: CGFloat = 120
                let reserve: CGFloat = manualPadOpen ? 260 : 12
                let available = max(minCanvas, totalH - handleH - reserve)
                let canvasH = totalH > 40 ? min(available, max(minCanvas, totalH * viewportRatio)) : 0

                VStack(spacing: 0) {
                    canvasView(isFullscreen: false)
                        .frame(height: canvasH)

                    // 40pt 拖拽把柄与快捷操作条
                    ZStack {
                        // 居中 44x4 拖拽把柄
                        Capsule()
                            .fill(Station.ink.opacity(0.45))
                            .frame(width: 44, height: 4)
                            .frame(width: 110, height: handleH)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture()
                                    .onChanged { v in
                                        let next = (canvasH + v.translation.height) / max(1, totalH)
                                        viewportRatio = min(0.86, max(0.26, next))
                                    }
                            )

                        HStack(spacing: 2) {
                            Button(action: onOpenPhoneInput) {
                                Image(systemName: "keyboard")
                                    .font(.system(size: 17))
                                    .foregroundStyle(Station.ink.opacity(0.7))
                                    .frame(width: 36, height: 36)
                            }
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.spring(duration: 0.35)) { fullscreen = true }
                            } label: {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 15))
                                    .foregroundStyle(Station.ink.opacity(0.7))
                                    .frame(width: 36, height: 36)
                            }
                            Button {
                                model.refreshWindows()
                                model.startCapture(model.activeTarget)
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 15))
                                    .foregroundStyle(Station.ink.opacity(0.7))
                                    .frame(width: 36, height: 36)
                            }

                            Spacer()

                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                model.sendMouse(kind: "wheel", delta: -1400)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.down.to.line")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text("回到底部")
                                        .font(.system(size: 12, weight: .medium))
                                }
                                .foregroundStyle(Station.ink.opacity(0.78))
                                .padding(.horizontal, 10)
                                .frame(height: 26)
                                .background(Color.black.opacity(0.055), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                    .frame(height: handleH)

                    // 下方留白区：默认 PaperGrid 纸面微网格，开启时展示 ManualGlassPad
                    if manualPadOpen {
                        ManualGlassPad(
                            model: model,
                            dragLocked: $dragLocked
                        )
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else {
                        PreviewGrid()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }

    private func canvasView(isFullscreen: Bool) -> some View {
        GeometryReader { geo in
            ZStack {
                Color.black

                if let image = model.latestFrame {
                    // EdgeFrost 柔边扩色：未缩放时消除生硬黑边
                    if zoomScale <= 1.02 {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .blur(radius: 18)
                            .opacity(0.32)
                            .clipped()
                    }

                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(zoomScale)
                        .offset(panOffset)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .contentShape(Rectangle())
                        .gesture(
                            SpatialTapGesture()
                                .onEnded { value in
                                    guard !manualPadOpen else { return }
                                    let nx = Double((value.location.x / max(1, geo.size.width)).clamped(to: 0...1))
                                    let ny = Double((value.location.y / max(1, geo.size.height)).clamped(to: 0...1))
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    triggerRipple(at: value.location)
                                    model.sendMouse(kind: "click", nx: nx, ny: ny, button: "left")
                                }
                        )
                        .simultaneousGesture(
                            MagnificationGesture()
                                .onChanged { val in
                                    zoomScale = min(4.0, max(1.0, lastZoom * val))
                                }
                                .onEnded { _ in
                                    lastZoom = zoomScale
                                    if zoomScale <= 1.05 {
                                        withAnimation(.spring(duration: 0.25)) {
                                            zoomScale = 1.0
                                            lastZoom = 1.0
                                            panOffset = .zero
                                            lastPan = .zero
                                        }
                                    }
                                }
                        )
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 12)
                                .onChanged { val in
                                    guard !manualPadOpen else { return }
                                    if zoomScale > 1.05 {
                                        panOffset = CGSize(
                                            width: lastPan.width + val.translation.width,
                                            height: lastPan.height + val.translation.height
                                        )
                                    } else {
                                        // 默认单指上下滑 = 远程滚轮
                                        let delta = Int(-val.velocity.height * 0.14)
                                        if abs(delta) > 8 {
                                            model.sendMouse(kind: "wheel", delta: delta)
                                        }
                                    }
                                }
                                .onEnded { _ in
                                    lastPan = panOffset
                                }
                        )

                    if let pt = ripplePoint {
                        Circle()
                            .fill(Color.black.opacity(0.45))
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            .frame(width: 26, height: 26)
                            .position(pt)
                            .allowsHitTesting(false)
                    }

                    if manualPadOpen, let c = model.cursorNorm {
                        Circle()
                            .fill(Color.white)
                            .overlay(Circle().stroke(Color.black, lineWidth: 2))
                            .frame(width: 12, height: 12)
                            .position(x: c.x * geo.size.width, y: c.y * geo.size.height)
                            .allowsHitTesting(false)
                    }
                } else {
                    VStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text("正在等待画面…")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: isFullscreen ? 0 : 10, style: .continuous))
        .padding(.horizontal, isFullscreen ? 0 : 12)
    }

    private func triggerRipple(at point: CGPoint) {
        ripplePoint = point
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            if ripplePoint == point { ripplePoint = nil }
        }
    }
}

/// 1:1 复刻 Sharkode `ManualGlassPad`：圆角 24pt 毛玻璃 + 完整 5 行紧凑虚拟键盘 + 圆角 16pt 触摸板
struct ManualGlassPad: View {
    @ObservedObject var model: SunbeamModel
    @Binding var dragLocked: Bool

    @State private var fnMode = false
    @State private var activeMods: Set<String> = []
    @State private var lastDrag: CGPoint?

    private let row1 = [("Esc", 0x1B), ("1", 0x31), ("2", 0x32), ("3", 0x33), ("4", 0x34), ("5", 0x35), ("6", 0x36), ("7", 0x37), ("8", 0x38), ("9", 0x39), ("0", 0x30), ("⌫", 0x08)]
    private let row1Fn = [("Esc", 0x1B), ("F1", 0x70), ("F2", 0x71), ("F3", 0x72), ("F4", 0x73), ("F5", 0x74), ("F6", 0x75), ("F7", 0x76), ("F8", 0x77), ("F9", 0x78), ("F10", 0x79), ("Del", 0x2E)]
    private let row2 = [("Tab", 0x09), ("Q", 0x51), ("W", 0x57), ("E", 0x45), ("R", 0x52), ("T", 0x54), ("Y", 0x59), ("U", 0x55), ("I", 0x49), ("O", 0x4F), ("P", 0x50)]
    private let row3 = [("A", 0x41), ("S", 0x53), ("D", 0x44), ("F", 0x46), ("G", 0x47), ("H", 0x48), ("J", 0x4A), ("K", 0x4B), ("L", 0x4C), ("↵", 0x0D)]
    private let row4 = [("Z", 0x5A), ("X", 0x58), ("C", 0x43), ("V", 0x56), ("B", 0x42), ("N", 0x4E), ("M", 0x4D), ("↑", 0x26), ("↓", 0x28), ("←", 0x25), ("→", 0x27)]

    var body: some View {
        VStack(spacing: 4) {
            // 5 行紧凑键盘（行距 3pt，键圆角 4pt，键底 #000@9%）
            keyRow(fnMode ? row1Fn : row1, height: 28)
            keyRow(row2, height: 33)
            keyRow(row3, height: 33)
            keyRow(row4, height: 33)

            // 第 5 行：Fn + 修饰键 + Space
            HStack(spacing: 3) {
                modKey(fnMode ? "ABC" : "Fn", active: fnMode) { fnMode.toggle() }
                modKey("Ctrl", active: activeMods.contains("ctrl")) { toggleMod("ctrl") }
                modKey("Alt", active: activeMods.contains("alt")) { toggleMod("alt") }
                modKey("Shift", active: activeMods.contains("shift")) { toggleMod("shift") }
                modKey("Win", active: activeMods.contains("win")) { toggleMod("win") }
                Button {
                    fireKey(0x20)
                } label: {
                    Text("Space")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Station.ink)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(Color.black.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                }
            }

            // 下方圆角 16pt 触摸板
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.black.opacity(0.045))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(dragLocked ? Station.online : .clear, lineWidth: 1.3)
                    )

                VStack(spacing: 3) {
                    Image(systemName: "hand.draw")
                        .font(.system(size: 22))
                        .foregroundStyle(Station.ink.opacity(0.25))
                    Text(dragLocked ? "拖拽锁定中 · 轻点解除" : "单指移光标 · 轻点左键 · 底部右键")
                        .font(.system(size: 11))
                        .foregroundStyle(dragLocked ? Station.online : Station.ink.opacity(0.4))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                model.sendMouse(kind: "click", button: "left")
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { v in
                        if let prev = lastDrag {
                            let dx = (v.location.x - prev.x) * model.touchpadSensitivity
                            let dy = (v.location.y - prev.y) * model.touchpadSensitivity
                            model.sendMouse(kind: "move_rel", dx: dx, dy: dy)
                        }
                        lastDrag = v.location
                    }
                    .onEnded { _ in lastDrag = nil }
            )

            // 触摸板底部操作键
            HStack(spacing: 6) {
                padBtn("左键", active: false) { model.sendMouse(kind: "click", button: "left") }
                padBtn(dragLocked ? "释放拖拽" : "拖拽锁定", active: dragLocked) {
                    dragLocked.toggle()
                    model.sendMouse(kind: dragLocked ? "down" : "up", button: "left")
                }
                padBtn("右键", active: false) { model.sendMouse(kind: "click", button: "right") }
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Station.ink.opacity(0.14), lineWidth: 0.75)
        )
    }

    private func keyRow(_ items: [(String, Int)], height: CGFloat) -> some View {
        HStack(spacing: 2.5) {
            ForEach(items, id: \.0) { label, vk in
                Button {
                    fireKey(vk)
                } label: {
                    Text(label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Station.ink)
                        .frame(maxWidth: .infinity, minHeight: height)
                        .background(Color.black.opacity(0.09), in: RoundedRectangle(cornerRadius: 4))
                }
            }
        }
    }

    private func modKey(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(active ? .white : Station.ink)
                .padding(.horizontal, 9)
                .frame(minHeight: 32)
                .background(active ? Station.lacquer : Color.black.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
        }
    }

    private func padBtn(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(active ? .white : Station.ink)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(active ? Station.lacquer : Color.black.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func toggleMod(_ mod: String) {
        if activeMods.contains(mod) {
            activeMods.remove(mod)
        } else {
            activeMods.insert(mod)
        }
    }

    private func fireKey(_ vk: Int) {
        UISelectionFeedbackGenerator().selectionChanged()
        model.sendKey(vk: vk, modifiers: Array(activeMods))
        activeMods.removeAll()
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
