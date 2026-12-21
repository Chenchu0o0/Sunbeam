import SwiftUI

/// 1:1 复刻 Sharkode `DesktopCanvas` + `EdgeFrost` 柔边扩色 + 40pt 拖拽把柄 + 5 行软键盘 `ManualGlassPad`
struct DesktopCanvasStage: View {
    @ObservedObject var model: SunbeamModel
    @Binding var manualPadOpen: Bool
    @Binding var fullscreen: Bool
    let onOpenPhoneInput: () -> Void
    let onOpenImageUpload: () -> Void

    @State private var viewportRatio: CGFloat = 0.56
    @State private var zoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var ripplePoint: CGPoint?
    @State private var dragLocked = false

    var body: some View {
        if fullscreen {
            ZStack(alignment: .bottom) {
                canvasView(isFullscreen: true)
                    .ignoresSafeArea()

                VStack(spacing: 10) {
                    HStack {
                        Spacer()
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
                    }
                    .padding(.horizontal, 14)

                    if manualPadOpen {
                        ManualGlassPad(
                            model: model,
                            dragLocked: $dragLocked
                        )
                        .frame(maxHeight: 330)
                        .padding(.horizontal, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.bottom, 14)
            }
        } else {
            GeometryReader { geo in
                let totalH = max(0, geo.size.height)
                let handleH: CGFloat = 40
                let minCanvas: CGFloat = 120
                let reserve: CGFloat = manualPadOpen ? min(totalH * 0.56, 350) : 12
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
                            Button(action: onOpenImageUpload) {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.system(size: 16))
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
            let containerSize = geo.size
            let imageSize = model.latestFrame?.size ?? .zero
            let fitRect = CanvasGeometry.fittedRect(imageSize: imageSize, in: containerSize)

            ZStack {
                Color.black

                if let image = model.latestFrame {
                    // EdgeFrost 柔边扩色：未缩放时消除生硬黑边
                    if zoomScale <= 1.02 {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: containerSize.width, height: containerSize.height)
                            .blur(radius: 18)
                            .opacity(0.32)
                            .clipped()
                            .allowsHitTesting(false)
                    }

                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: containerSize.width, height: containerSize.height)
                        .scaleEffect(zoomScale, anchor: .center)
                        .offset(panOffset)
                        .allowsHitTesting(false)

                    if let pt = ripplePoint {
                        Circle()
                            .fill(Color.black.opacity(0.45))
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            .frame(width: 26, height: 26)
                            .position(pt)
                            .allowsHitTesting(false)
                    }

                    if manualPadOpen, let c = model.cursorNorm {
                        let cursorPt = CanvasGeometry.viewPoint(
                            for: c,
                            fittedRect: fitRect,
                            containerSize: containerSize,
                            zoomScale: zoomScale,
                            panOffset: panOffset
                        )
                        Circle()
                            .fill(Color.white)
                            .overlay(Circle().stroke(Color.black, lineWidth: 2))
                            .frame(width: 12, height: 12)
                            .position(cursorPt)
                            .allowsHitTesting(false)
                    }

                    // 顶层稳定坐标系原生 UIKit 手势层（不受 scaleEffect 影响）
                    CanvasGestureOverlay(
                        containerSize: containerSize,
                        imageSize: imageSize,
                        zoomScale: $zoomScale,
                        panOffset: $panOffset,
                        onTap: { pt in
                            guard let norm = CanvasGeometry.normalizedPoint(
                                for: pt,
                                fittedRect: fitRect,
                                containerSize: containerSize,
                                zoomScale: zoomScale,
                                panOffset: panOffset
                            ) else { return }
                            guard model.phase == .connected else {
                                model.showNotice("当前未连接到电脑，正在尝试重连…", duration: 3.0)
                                model.handleAppBecameActive()
                                return
                            }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            triggerRipple(at: pt)
                            model.sendMouse(kind: "click", nx: Double(norm.x), ny: Double(norm.y), button: "left")
                        },
                        onLongPress: { pt in
                            guard let norm = CanvasGeometry.normalizedPoint(
                                for: pt,
                                fittedRect: fitRect,
                                containerSize: containerSize,
                                zoomScale: zoomScale,
                                panOffset: panOffset
                            ) else { return }
                            guard model.phase == .connected else {
                                model.showNotice("当前未连接到电脑，正在尝试重连…", duration: 3.0)
                                model.handleAppBecameActive()
                                return
                            }
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            triggerRipple(at: pt)
                            model.sendMouse(kind: "click", nx: Double(norm.x), ny: Double(norm.y), button: "right")
                        },
                        onWheel: { delta, startPt in
                            guard model.phase == .connected else { return }
                            let norm = startPt.flatMap {
                                CanvasGeometry.normalizedPoint(
                                    for: $0,
                                    fittedRect: fitRect,
                                    containerSize: containerSize,
                                    zoomScale: zoomScale,
                                    panOffset: panOffset
                                )
                            }
                            model.sendMouse(
                                kind: "wheel",
                                nx: norm.map { Double($0.x) },
                                ny: norm.map { Double($0.y) },
                                delta: delta
                            )
                        }
                    )
                    .frame(width: containerSize.width, height: containerSize.height)

                    if zoomScale > 1.05 {
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.spring(duration: 0.25)) {
                                zoomScale = 1.0
                                panOffset = .zero
                            }
                        } label: {
                            Text("1:1")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(10)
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
            .frame(width: containerSize.width, height: containerSize.height)
            .clipped()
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
    @State private var dragStartPoint: CGPoint?
    @State private var dragStartTime: Date?
    @State private var dragMoved: CGFloat = 0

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
            .frame(maxWidth: .infinity, minHeight: 68, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if dragStartPoint == nil {
                            dragStartPoint = v.startLocation
                            dragStartTime = Date()
                            dragMoved = 0
                            lastDrag = v.location
                            return
                        }
                        if let start = dragStartPoint {
                            let dist = hypot(v.location.x - start.x, v.location.y - start.y)
                            dragMoved = max(dragMoved, dist)
                        }
                        if dragMoved >= 4, let prev = lastDrag {
                            let dx = (v.location.x - prev.x) * model.touchpadSensitivity
                            let dy = (v.location.y - prev.y) * model.touchpadSensitivity
                            model.sendMouse(kind: "move_rel", dx: dx, dy: dy)
                        }
                        lastDrag = v.location
                    }
                    .onEnded { _ in
                        let elapsed = Date().timeIntervalSince(dragStartTime ?? Date())
                        if dragMoved < 7 && elapsed < 0.30 {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            model.sendMouse(kind: "click", button: "left")
                        }
                        dragStartPoint = nil
                        dragStartTime = nil
                        dragMoved = 0
                        lastDrag = nil
                    }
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

private enum CanvasGeometry {
    static func fittedRect(imageSize: CGSize, in containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }
        let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(
            x: (containerSize.width - w) * 0.5,
            y: (containerSize.height - h) * 0.5,
            width: w,
            height: h
        )
    }

    static func clampedPan(
        _ proposed: CGSize,
        zoomScale: CGFloat,
        fittedRect: CGRect,
        containerSize: CGSize
    ) -> CGSize {
        guard zoomScale > 1.01 else { return .zero }
        let maxX = max(0, (fittedRect.width * zoomScale - containerSize.width) * 0.5)
        let maxY = max(0, (fittedRect.height * zoomScale - containerSize.height) * 0.5)
        return CGSize(
            width: proposed.width.clamped(to: -maxX...maxX),
            height: proposed.height.clamped(to: -maxY...maxY)
        )
    }

    static func normalizedPoint(
        for containerPoint: CGPoint,
        fittedRect: CGRect,
        containerSize: CGSize,
        zoomScale: CGFloat,
        panOffset: CGSize,
        edgeTolerance: CGFloat = 12
    ) -> CGPoint? {
        guard fittedRect.width > 0, fittedRect.height > 0 else { return nil }
        let cx = containerSize.width * 0.5
        let cy = containerSize.height * 0.5
        let safeZoom = max(0.01, zoomScale)
        let unscaledX = (containerPoint.x - panOffset.width - cx) / safeZoom + cx
        let unscaledY = (containerPoint.y - panOffset.height - cy) / safeZoom + cy

        let expanded = fittedRect.insetBy(dx: -edgeTolerance, dy: -edgeTolerance)
        guard expanded.contains(CGPoint(x: unscaledX, y: unscaledY)) else { return nil }

        let nx = ((unscaledX - fittedRect.minX) / fittedRect.width).clamped(to: 0...1)
        let ny = ((unscaledY - fittedRect.minY) / fittedRect.height).clamped(to: 0...1)
        return CGPoint(x: nx, y: ny)
    }

    static func viewPoint(
        for normalized: CGPoint,
        fittedRect: CGRect,
        containerSize: CGSize,
        zoomScale: CGFloat,
        panOffset: CGSize
    ) -> CGPoint {
        let baseX = fittedRect.minX + normalized.x.clamped(to: 0...1) * fittedRect.width
        let baseY = fittedRect.minY + normalized.y.clamped(to: 0...1) * fittedRect.height
        let cx = containerSize.width * 0.5
        let cy = containerSize.height * 0.5
        return CGPoint(
            x: (baseX - cx) * zoomScale + cx + panOffset.width,
            y: (baseY - cy) * zoomScale + cy + panOffset.height
        )
    }
}

private struct CanvasGestureOverlay: UIViewRepresentable {
    let containerSize: CGSize
    let imageSize: CGSize
    @Binding var zoomScale: CGFloat
    @Binding var panOffset: CGSize
    let onTap: (CGPoint) -> Void
    let onLongPress: (CGPoint) -> Void
    let onWheel: (Int, CGPoint?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.45

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.delegate = context.coordinator

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator

        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(longPress)
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: CanvasGestureOverlay
        private var pinchStartZoom: CGFloat = 1.0
        private var panStartOffset: CGSize = .zero
        private var wheelAccum: CGFloat = 0
        private var wheelStartPoint: CGPoint?
        private var wheelSentFirst = false

        init(parent: CanvasGestureOverlay) {
            self.parent = parent
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if gestureRecognizer is UIPinchGestureRecognizer || otherGestureRecognizer is UIPinchGestureRecognizer {
                return true
            }
            return false
        }

        @objc func handleTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended else { return }
            parent.onTap(gr.location(in: gr.view))
        }

        @objc func handleLongPress(_ gr: UILongPressGestureRecognizer) {
            guard gr.state == .began else { return }
            parent.onLongPress(gr.location(in: gr.view))
        }

        @objc func handlePinch(_ gr: UIPinchGestureRecognizer) {
            let fitRect = CanvasGeometry.fittedRect(imageSize: parent.imageSize, in: parent.containerSize)
            switch gr.state {
            case .began:
                pinchStartZoom = parent.zoomScale
            case .changed:
                let nextZoom = (pinchStartZoom * gr.scale).clamped(to: 1.0...4.0)
                parent.zoomScale = nextZoom
                parent.panOffset = CanvasGeometry.clampedPan(
                    parent.panOffset,
                    zoomScale: nextZoom,
                    fittedRect: fitRect,
                    containerSize: parent.containerSize
                )
            case .ended, .cancelled, .failed:
                if parent.zoomScale <= 1.05 {
                    withAnimation(.spring(duration: 0.25)) {
                        parent.zoomScale = 1.0
                        parent.panOffset = .zero
                    }
                }
            default:
                break
            }
        }

        @objc func handlePan(_ gr: UIPanGestureRecognizer) {
            let fitRect = CanvasGeometry.fittedRect(imageSize: parent.imageSize, in: parent.containerSize)
            let translation = gr.translation(in: gr.view)
            switch gr.state {
            case .began:
                panStartOffset = parent.panOffset
                wheelAccum = 0
                wheelStartPoint = gr.location(in: gr.view)
                wheelSentFirst = false
            case .changed:
                if parent.zoomScale > 1.05 {
                    let proposed = CGSize(
                        width: panStartOffset.width + translation.x,
                        height: panStartOffset.height + translation.y
                    )
                    parent.panOffset = CanvasGeometry.clampedPan(
                        proposed,
                        zoomScale: parent.zoomScale,
                        fittedRect: fitRect,
                        containerSize: parent.containerSize
                    )
                } else {
                    let deltaY = translation.y - wheelAccum
                    if abs(deltaY) >= 18 {
                        let steps = Int(deltaY / 18)
                        wheelAccum += CGFloat(steps) * 18
                        let anchor = wheelSentFirst ? nil : wheelStartPoint
                        wheelSentFirst = true
                        // 手指上滑 deltaY < 0 -> 滚轮向下（负值）；下滑 deltaY > 0 -> 滚轮向上（正值）
                        parent.onWheel(steps * 120, anchor)
                    }
                }
            case .ended, .cancelled, .failed:
                wheelAccum = 0
                wheelStartPoint = nil
                wheelSentFirst = false
            default:
                break
            }
        }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
