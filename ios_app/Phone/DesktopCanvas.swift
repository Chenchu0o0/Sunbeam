import SwiftUI

/// 组合键与 PC 功能键共享定义
private enum DeckKeyDefs {
    static let mods: [(id: String, symbol: String)] = [
        ("ctrl", "⌃"),
        ("alt", "⌥"),
        ("shift", "⇧"),
        ("win", "⌘"),
    ]

    static let primaryKeys: [(label: String, vk: Int)] = [
        ("Esc", 0x1B),
        ("Tab", 0x09),
        ("⌫", 0x08),
        ("↵", 0x0D),
        ("Del", 0x2E),
        ("Space", 0x20),
    ]

    static let fnKeys: [(label: String, vk: Int)] = [
        ("F1", 0x70), ("F2", 0x71), ("F3", 0x72), ("F4", 0x73),
        ("F5", 0x74), ("F6", 0x75), ("F7", 0x76), ("F8", 0x77),
        ("F9", 0x78), ("F10", 0x79), ("F11", 0x7A), ("F12", 0x7B),
        ("Home", 0x24), ("End", 0x23), ("PgUp", 0x21), ("PgDn", 0x22),
    ]

    // 高频快捷键字母优先排列，随后补齐其余 A-Z 与 0-9
    static let comboKeys: [(label: String, vk: Int)] = [
        ("C", 0x43), ("V", 0x56), ("X", 0x58), ("Z", 0x5A), ("A", 0x41),
        ("S", 0x53), ("P", 0x50), ("K", 0x4B), ("F", 0x46), ("W", 0x57),
        ("R", 0x52), ("N", 0x4E), ("D", 0x44), ("T", 0x54), ("L", 0x4C),
        ("B", 0x42), ("E", 0x45), ("G", 0x47), ("H", 0x48), ("I", 0x49),
        ("J", 0x4A), ("M", 0x4D), ("O", 0x4F), ("Q", 0x51), ("U", 0x55),
        ("Y", 0x59),
        ("1", 0x31), ("2", 0x32), ("3", 0x33), ("4", 0x34), ("5", 0x35),
        ("6", 0x36), ("7", 0x37), ("8", 0x38), ("9", 0x39), ("0", 0x30),
    ]

    static func shouldShowComboRail(_ mods: Set<String>) -> Bool {
        mods.contains("ctrl") || mods.contains("alt") || mods.contains("win")
    }
}

/// Sunbeam 远程视窗舞台：14pt 圆角视窗、全屏透明触控与可隐形微浮岛、非全屏非对称精密控制台
struct RemoteStageView: View {
    @ObservedObject var model: SunbeamModel
    @Binding var manualPadOpen: Bool
    @Binding var fullscreen: Bool
    let phoneInputActive: Bool
    let onOpenPhoneInput: () -> Void
    let onOpenImageUpload: () -> Void

    @State private var viewportRatio: CGFloat = 0.58
    @State private var zoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var ripplePoint: CGPoint?
    @State private var dragLocked = false
    @State private var refreshAngle: Double = 0

    // 全屏态专属状态
    @State private var dockCollapsed = false
    @State private var fullscreenTrackpad = false
    @State private var fullscreenMods: Set<String> = []
    @State private var fullscreenFnMode = false

    var body: some View {
        if fullscreen {
            ZStack {
                canvasView(isFullscreen: true)
                    .ignoresSafeArea()

                // 全屏顶部浮层：触控模式微胶囊 + 深色毛玻璃通知提示（互不遮挡）
                VStack(spacing: 8) {
                    if fullscreenTrackpad {
                        HStack(spacing: 10) {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(SunbeamTheme.online)
                                    .frame(width: 6, height: 6)
                                Text(dragLocked ? "拖拽锁定中" : "触控模式")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.white)
                            }

                            Rectangle()
                                .fill(Color.white.opacity(0.2))
                                .frame(width: 0.6, height: 12)

                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                toggleDragLock()
                            } label: {
                                Image(systemName: dragLocked ? "lock.fill" : "lock.open")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(dragLocked ? SunbeamTheme.online : .white.opacity(0.88))
                                    .frame(width: 24, height: 22)
                            }

                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                withAnimation(.spring(duration: 0.25)) {
                                    fullscreenTrackpad = false
                                    releaseDragLockIfNeeded()
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .frame(width: 22, height: 22)
                            }
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Color(white: 0.08).opacity(0.84), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.5))
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if let notice = model.transientNotice {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.85))
                            Text(notice)
                                .font(.caption)
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            Button {
                                model.dismissNotice()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.72))
                                    .frame(width: 22, height: 22)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Color(white: 0.08).opacity(0.88),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.white.opacity(0.14), lineWidth: 0.5)
                        )
                        .padding(.horizontal, 16)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    Spacer()
                }
                .padding(.top, 8)

                // 底部 40pt 可隐形哑光石墨微浮岛（打开系统输入栏时自动让位）
                if !phoneInputActive {
                    VStack {
                        Spacer()
                        FullscreenFloatingDock(
                            model: model,
                            collapsed: $dockCollapsed,
                            trackpadActive: $fullscreenTrackpad,
                            activeMods: $fullscreenMods,
                            fnMode: $fullscreenFnMode,
                            onOpenPhoneInput: onOpenPhoneInput,
                            onExitFullscreen: exitFullscreen
                        )
                        .padding(.horizontal, 14)
                        .padding(.bottom, dockCollapsed ? 6 : 12)
                    }
                }
            }
        } else {
            GeometryReader { geo in
                let totalH = max(0, geo.size.height)
                let handleH: CGFloat = 38
                let minCanvas: CGFloat = 120
                let reserve: CGFloat = manualPadOpen ? min(totalH * 0.42, 224) : 12
                let available = max(minCanvas, totalH - handleH - reserve)
                let canvasH = totalH > 40 ? min(available, max(minCanvas, totalH * viewportRatio)) : 0

                VStack(spacing: 0) {
                    canvasView(isFullscreen: false)
                        .frame(height: canvasH)

                    // 38pt 极简调节与工具条
                    ZStack {
                        VStack(spacing: 3) {
                            Capsule()
                                .fill(SunbeamTheme.ink.opacity(0.28))
                                .frame(width: 28, height: 1.5)
                            Capsule()
                                .fill(SunbeamTheme.ink.opacity(0.28))
                                .frame(width: 28, height: 1.5)
                        }
                        .frame(width: 96, height: handleH)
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
                                    .font(.system(size: 16.5))
                                    .foregroundStyle(SunbeamTheme.ink.opacity(0.75))
                                    .frame(width: 36, height: 36)
                            }
                            Button(action: onOpenImageUpload) {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.system(size: 15.5))
                                    .foregroundStyle(SunbeamTheme.ink.opacity(0.75))
                                    .frame(width: 36, height: 36)
                            }
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.spring(duration: 0.34)) {
                                    dockCollapsed = false
                                    fullscreenTrackpad = false
                                    fullscreen = true
                                }
                            } label: {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(SunbeamTheme.ink.opacity(0.75))
                                    .frame(width: 36, height: 36)
                            }
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.easeInOut(duration: 0.45)) {
                                    refreshAngle += 360
                                }
                                if model.phase == .connected {
                                    model.refreshWindows()
                                    model.startCapture(model.activeTarget)
                                    model.sendJSON(["type": "ping", "ts": Int64(Date().timeIntervalSince1970 * 1000)])
                                    model.showNotice("已刷新窗口与画面", duration: 1.5)
                                } else if let profile = model.activeProfile {
                                    model.showNotice("正在重新连接电脑…", duration: 2.0)
                                    Task { await model.connectHost(profile) }
                                }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(SunbeamTheme.ink.opacity(0.75))
                                    .rotationEffect(.degrees(refreshAngle))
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
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .foregroundStyle(SunbeamTheme.ink.opacity(0.82))
                                .padding(.horizontal, 10)
                                .frame(height: 26)
                                .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                                )
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .frame(height: handleH)

                    // 下方留白区：默认精密点阵背景，开启时展示非对称精密控制台
                    if manualPadOpen {
                        RemoteControlDeck(
                            model: model,
                            dragLocked: $dragLocked,
                            onOpenPhoneInput: onOpenPhoneInput
                        )
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else {
                        SunbeamBackdrop()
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
            let showCursor = (manualPadOpen && !isFullscreen) || (isFullscreen && fullscreenTrackpad)

            ZStack {
                if model.latestFrame != nil {
                    Color.black
                } else {
                    ZStack {
                        SunbeamTheme.surface
                        SunbeamBackdrop()
                    }
                }

                if let image = model.latestFrame {
                    // 未缩放时以柔和模糊底图填充留边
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

                    if showCursor, let c = model.cursorNorm {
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

                    // 手势交互层：全屏开启触控模式时切换为透明相对触控层（零遮挡），否则为直点/缩放/滚轮层
                    if isFullscreen && fullscreenTrackpad {
                        TrackpadGestureOverlay(
                            sensitivity: model.touchpadSensitivity,
                            onMoveRel: { dx, dy in
                                guard model.phase == .connected else { return }
                                model.sendMouse(kind: "move_rel", dx: dx, dy: dy)
                            },
                            onLeftClick: {
                                guard model.phase == .connected else { return }
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                model.sendMouse(kind: "click", button: "left")
                            },
                            onRightClick: {
                                guard model.phase == .connected else { return }
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                model.sendMouse(kind: "click", button: "right")
                            },
                            onWheel: { delta in
                                guard model.phase == .connected else { return }
                                model.sendMouse(kind: "wheel", delta: delta)
                            }
                        )
                        .frame(width: containerSize.width, height: containerSize.height)
                    } else {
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
                    }

                    if zoomScale > 1.05 && !(isFullscreen && fullscreenTrackpad) {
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
                    stagePlaceholderView
                }
            }
            .frame(width: containerSize.width, height: containerSize.height)
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: isFullscreen ? 0 : 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: isFullscreen ? 0 : 14, style: .continuous)
                .stroke(isFullscreen ? Color.clear : SunbeamTheme.hairline, lineWidth: 0.6)
        )
        .padding(.horizontal, isFullscreen ? 0 : 16)
    }

    private var stagePlaceholderView: some View {
        let hostName = model.activeProfile?.displayName ?? "电脑"
        let isBusy: Bool = {
            switch model.phase {
            case .connecting, .reconnecting, .connected:
                return true
            case .disconnected, .failed:
                return false
            }
        }()
        let titleText: String = {
            switch model.phase {
            case .connecting:
                return "正在连接 \(hostName)"
            case .reconnecting:
                return "正在重连 \(hostName)"
            case .connected:
                return "同步画面中"
            case .disconnected:
                return "未连接到电脑"
            case .failed(let msg):
                return msg.isEmpty ? "连接失败" : msg
            }
        }()

        return VStack(spacing: 12) {
            SunbeamBrandMark(size: 52, elevated: true)

            SunbeamWordmark(showMark: false, fontSize: 17, animatedShimmer: isBusy)

            Text(titleText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(SunbeamTheme.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 28)

            if isBusy, let route = model.activeRoute {
                Text(route.rawValue)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(SunbeamTheme.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(SunbeamTheme.subtleFill, in: Capsule())
                    .overlay(Capsule().stroke(SunbeamTheme.hairline, lineWidth: 0.5))
            } else if !isBusy, let profile = model.activeProfile {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await model.connectHost(profile) }
                } label: {
                    Text("重新连接")
                }
                .buttonStyle(SunbeamButtonStyle(primary: true, compact: true))
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 20)
    }

    private func toggleDragLock() {
        dragLocked.toggle()
        model.sendMouse(kind: dragLocked ? "down" : "up", button: "left")
    }

    private func releaseDragLockIfNeeded() {
        if dragLocked {
            dragLocked = false
            model.sendMouse(kind: "up", button: "left")
        }
    }

    private func exitFullscreen() {
        UISelectionFeedbackGenerator().selectionChanged()
        releaseDragLockIfNeeded()
        withAnimation(.spring(duration: 0.32)) {
            fullscreenTrackpad = false
            dockCollapsed = false
            fullscreenMods.removeAll()
            fullscreenFnMode = false
            fullscreen = false
        }
    }

    private func triggerRipple(at point: CGPoint) {
        ripplePoint = point
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            if ripplePoint == point { ripplePoint = nil }
        }
    }
}

// MARK: - 全屏可隐形 40pt 哑光石墨微浮岛
private struct FullscreenFloatingDock: View {
    @ObservedObject var model: SunbeamModel
    @Binding var collapsed: Bool
    @Binding var trackpadActive: Bool
    @Binding var activeMods: Set<String>
    @Binding var fnMode: Bool
    let onOpenPhoneInput: () -> Void
    let onExitFullscreen: () -> Void

    private var showComboRail: Bool {
        DeckKeyDefs.shouldShowComboRail(activeMods)
    }

    var body: some View {
        VStack(spacing: 6) {
            if collapsed {
                // 隐形收起态：48×4.5pt 微型光束指示条，点击或上滑即可浮出
                ZStack {
                    Color.clear.frame(width: 120, height: 28)
                    Capsule()
                        .fill(Color.white.opacity(0.68))
                        .frame(width: 48, height: 4.5)
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.spring(duration: 0.28, bounce: 0.08)) {
                        collapsed = false
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 8)
                        .onEnded { v in
                            if v.translation.height < -10 {
                                UISelectionFeedbackGenerator().selectionChanged()
                                withAnimation(.spring(duration: 0.28, bounce: 0.08)) {
                                    collapsed = false
                                }
                            }
                        }
                )
            } else {
                // 点亮 Ctrl / Alt / Win 时按需浮出的单行字母组合键条
                if showComboRail {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(DeckKeyDefs.comboKeys, id: \.vk) { item in
                                Button {
                                    fireKey(item.vk)
                                } label: {
                                    Text(item.label)
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.white)
                                        .frame(minWidth: 26, minHeight: 26)
                                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                    .frame(maxWidth: 480)
                    .frame(height: 34)
                    .background(Color(white: 0.08).opacity(0.88), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.5)
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // 40pt 主微浮岛
                HStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            dockKey("Esc", 0x1B)
                            dockKey("Tab", 0x09)

                            ForEach(DeckKeyDefs.mods, id: \.id) { mod in
                                dockModKey(mod.symbol, id: mod.id)
                            }

                            if fnMode {
                                ForEach(DeckKeyDefs.fnKeys, id: \.vk) { item in
                                    dockKey(item.label, item.vk)
                                }
                            } else {
                                dockIconKey("arrow.left", 0x25)
                                dockIconKey("arrow.up", 0x26)
                                dockIconKey("arrow.down", 0x28)
                                dockIconKey("arrow.right", 0x27)
                                dockKey("⌫", 0x08)
                                dockKey("↵", 0x0D)
                            }

                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                withAnimation(.easeOut(duration: 0.16)) {
                                    fnMode.toggle()
                                }
                            } label: {
                                Text(fnMode ? "常用" : "Fn")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(fnMode ? SunbeamTheme.ink : .white.opacity(0.85))
                                    .padding(.horizontal, 7)
                                    .frame(height: 28)
                                    .background(
                                        fnMode ? Color.white : Color.white.opacity(0.1),
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )
                            }
                        }
                    }

                    Rectangle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 0.6, height: 20)

                    HStack(spacing: 2) {
                        dockActionIcon("keyboard", active: false, action: onOpenPhoneInput)
                        dockActionIcon("hand.draw", active: trackpadActive) {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.spring(duration: 0.25)) {
                                trackpadActive.toggle()
                            }
                        }
                        dockActionIcon("chevron.down", active: false) {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.spring(duration: 0.28, bounce: 0.08)) {
                                activeMods.removeAll()
                                collapsed = true
                            }
                        }
                        dockActionIcon("arrow.down.right.and.arrow.up.left", active: false, action: onExitFullscreen)
                    }
                }
                .padding(.horizontal, 7)
                .frame(maxWidth: 520)
                .frame(height: 40)
                .background(Color(white: 0.08).opacity(0.88), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.15), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.28), radius: 12, y: 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.26, bounce: 0.06), value: showComboRail)
    }

    private func dockKey(_ label: String, _ vk: Int) -> some View {
        Button {
            fireKey(vk)
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 7)
                .frame(height: 28)
                .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private func dockIconKey(_ symbol: String, _ vk: Int) -> some View {
        Button {
            fireKey(vk)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .frame(width: 28, height: 28)
                .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private func dockModKey(_ symbol: String, id: String) -> some View {
        let active = activeMods.contains(id)
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            if active {
                activeMods.remove(id)
            } else {
                activeMods.insert(id)
            }
        } label: {
            HStack(spacing: 3) {
                Circle()
                    .fill(active ? SunbeamTheme.online : Color.white.opacity(0.28))
                    .frame(width: 4, height: 4)
                Text(symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(active ? SunbeamTheme.ink : .white.opacity(0.92))
            }
            .padding(.horizontal, 7)
            .frame(height: 28)
            .background(
                active ? Color.white : Color.white.opacity(0.1),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
        }
    }

    private func dockActionIcon(_ symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(active ? SunbeamTheme.ink : .white.opacity(0.9))
                .frame(width: 30, height: 30)
                .background(
                    active ? Color.white : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
        }
    }

    private func fireKey(_ vk: Int) {
        UISelectionFeedbackGenerator().selectionChanged()
        model.sendKey(vk: vk, modifiers: Array(activeMods))
        activeMods.removeAll()
    }
}

// MARK: - 非全屏精密光学控制台：顶部命令轨 + 左 70% 点阵触控区 + 右 30% 十字微盘
struct RemoteControlDeck: View {
    @ObservedObject var model: SunbeamModel
    @Binding var dragLocked: Bool
    let onOpenPhoneInput: () -> Void

    @State private var fnMode = false
    @State private var activeMods: Set<String> = []

    private var showComboRail: Bool {
        DeckKeyDefs.shouldShowComboRail(activeMods)
    }

    var body: some View {
        VStack(spacing: 8) {
            // 顶部命令轨（左：指示灯粘滞修饰键 | 发丝分隔 | 右：横滑 PC 功能键）
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(DeckKeyDefs.mods, id: \.id) { mod in
                        railModKey(mod.symbol, id: mod.id)
                    }
                }

                Rectangle()
                    .fill(SunbeamTheme.hairline)
                    .frame(width: 0.6, height: 18)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        if fnMode {
                            ForEach(DeckKeyDefs.fnKeys, id: \.vk) { item in
                                railKey(item.label, item.vk)
                            }
                        } else {
                            ForEach(DeckKeyDefs.primaryKeys, id: \.vk) { item in
                                railKey(item.label, item.vk)
                            }
                        }

                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.easeOut(duration: 0.16)) {
                                fnMode.toggle()
                            }
                        } label: {
                            Text(fnMode ? "常用" : "Fn")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(fnMode ? .white : SunbeamTheme.ink)
                                .padding(.horizontal, 8)
                                .frame(height: 30)
                                .background(
                                    fnMode ? SunbeamTheme.graphite : SunbeamTheme.subtleFill,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                )
                        }
                    }
                }
            }

            // 按需组合键轨：仅点亮 Ctrl / Alt / Win 时自动展开
            if showComboRail {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(DeckKeyDefs.comboKeys, id: \.vk) { item in
                            Button {
                                fireKey(item.vk)
                            } label: {
                                Text(item.label)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(SunbeamTheme.ink)
                                    .frame(minWidth: 28, minHeight: 28)
                                    .background(SunbeamTheme.canvas, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(SunbeamTheme.hairline, lineWidth: 0.5)
                                    )
                            }
                        }
                    }
                }
                .frame(height: 30)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // 下方左右 7:3 非对称控制区
            HStack(spacing: 8) {
                // 左侧 70%：精密点阵触控区（无底部笨重三连按键）
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(SunbeamTheme.canvas)
                        .overlay(
                            SunbeamBackdrop()
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(dragLocked ? SunbeamTheme.online : SunbeamTheme.hairline, lineWidth: dragLocked ? 1.3 : 0.6)
                        )

                    // 极细中心十字微标与简洁说明
                    VStack(spacing: 7) {
                        ZStack {
                            Rectangle()
                                .fill(dragLocked ? SunbeamTheme.online.opacity(0.65) : SunbeamTheme.secondary.opacity(0.28))
                                .frame(width: 14, height: 1)
                            Rectangle()
                                .fill(dragLocked ? SunbeamTheme.online.opacity(0.65) : SunbeamTheme.secondary.opacity(0.28))
                                .frame(width: 1, height: 14)
                        }
                        Text(dragLocked ? "拖拽锁定中" : "单指光标 · 轻点左键 · 双指右键")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(dragLocked ? SunbeamTheme.online : SunbeamTheme.secondary.opacity(0.85))
                    }
                    .allowsHitTesting(false)

                    TrackpadGestureOverlay(
                        sensitivity: model.touchpadSensitivity,
                        onMoveRel: { dx, dy in
                            model.sendMouse(kind: "move_rel", dx: dx, dy: dy)
                        },
                        onLeftClick: {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            model.sendMouse(kind: "click", button: "left")
                        },
                        onRightClick: {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            model.sendMouse(kind: "click", button: "right")
                        },
                        onWheel: { delta in
                            model.sendMouse(kind: "wheel", delta: delta)
                        }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .frame(maxWidth: .infinity, minHeight: 132, maxHeight: .infinity)

                // 右侧 30%：竖向精密键柱（四向十字微盘 + 拖拽锁定 / 系统键盘）
                VStack(spacing: 7) {
                    VStack(spacing: 3) {
                        HStack(spacing: 3) {
                            Color.clear.frame(width: 31, height: 29)
                            dpadButton("arrow.up", 0x26)
                            Color.clear.frame(width: 31, height: 29)
                        }
                        HStack(spacing: 3) {
                            dpadButton("arrow.left", 0x25)
                            Button {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                model.sendMouse(kind: "click", button: "right")
                            } label: {
                                Text("R")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(SunbeamTheme.secondary)
                                    .frame(width: 31, height: 29)
                                    .background(SunbeamTheme.canvas, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .stroke(SunbeamTheme.hairline, lineWidth: 0.5)
                                    )
                            }
                            dpadButton("arrow.right", 0x27)
                        }
                        HStack(spacing: 3) {
                            Color.clear.frame(width: 31, height: 29)
                            dpadButton("arrow.down", 0x28)
                            Color.clear.frame(width: 31, height: 29)
                        }
                    }

                    HStack(spacing: 5) {
                        // 拖拽锁定开关
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            dragLocked.toggle()
                            model.sendMouse(kind: dragLocked ? "down" : "up", button: "left")
                        } label: {
                            HStack(spacing: 3) {
                                Circle()
                                    .fill(dragLocked ? SunbeamTheme.online : SunbeamTheme.secondary.opacity(0.35))
                                    .frame(width: 4, height: 4)
                                Image(systemName: dragLocked ? "lock.fill" : "hand.tap")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(dragLocked ? .white : SunbeamTheme.ink)
                            }
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(
                                dragLocked ? SunbeamTheme.graphite : SunbeamTheme.subtleFill,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                        }

                        // 一键呼出系统键盘
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            onOpenPhoneInput()
                        } label: {
                            Image(systemName: "keyboard")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(SunbeamTheme.ink)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(
                                    SunbeamTheme.subtleFill,
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                        }
                    }
                }
                .frame(width: 102)
            }
        }
        .padding(10)
        .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
        )
        .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
        .animation(.spring(duration: 0.24, bounce: 0.06), value: showComboRail)
    }

    private func railModKey(_ symbol: String, id: String) -> some View {
        let active = activeMods.contains(id)
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            if active {
                activeMods.remove(id)
            } else {
                activeMods.insert(id)
            }
        } label: {
            VStack(spacing: 2) {
                Circle()
                    .fill(active ? SunbeamTheme.online : SunbeamTheme.secondary.opacity(0.28))
                    .frame(width: 4, height: 4)
                Text(symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(active ? .white : SunbeamTheme.ink)
            }
            .frame(width: 30, height: 30)
            .background(
                active ? SunbeamTheme.graphite : SunbeamTheme.subtleFill,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
        }
    }

    private func railKey(_ label: String, _ vk: Int) -> some View {
        Button {
            fireKey(vk)
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(SunbeamTheme.ink)
                .padding(.horizontal, 9)
                .frame(height: 30)
                .background(SunbeamTheme.subtleFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private func dpadButton(_ symbol: String, _ vk: Int) -> some View {
        Button {
            fireKey(vk)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SunbeamTheme.ink)
                .frame(width: 31, height: 29)
                .background(SunbeamTheme.subtleFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private func fireKey(_ vk: Int) {
        UISelectionFeedbackGenerator().selectionChanged()
        model.sendKey(vk: vk, modifiers: Array(activeMods))
        activeMods.removeAll()
    }
}

// MARK: - 原生相对触控板手势层（支持单指光标、轻点左键、双指右键、双指滚轮）
private struct TrackpadGestureOverlay: UIViewRepresentable {
    let sensitivity: Double
    let onMoveRel: (Double, Double) -> Void
    let onLeftClick: () -> Void
    let onRightClick: () -> Void
    let onWheel: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTouchesRequired = 1

        let twoFingerTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerTap(_:)))
        twoFingerTap.numberOfTouchesRequired = 2
        singleTap.require(toFail: twoFingerTap)

        let oneFingerPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleOneFingerPan(_:)))
        oneFingerPan.minimumNumberOfTouches = 1
        oneFingerPan.maximumNumberOfTouches = 1

        let twoFingerPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerPan(_:)))
        twoFingerPan.minimumNumberOfTouches = 2
        twoFingerPan.maximumNumberOfTouches = 2

        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(twoFingerTap)
        view.addGestureRecognizer(oneFingerPan)
        view.addGestureRecognizer(twoFingerPan)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject {
        var parent: TrackpadGestureOverlay
        private var lastPanTranslation: CGPoint = .zero
        private var wheelAccum: CGFloat = 0

        init(parent: TrackpadGestureOverlay) {
            self.parent = parent
        }

        @objc func handleSingleTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended else { return }
            parent.onLeftClick()
        }

        @objc func handleTwoFingerTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended else { return }
            parent.onRightClick()
        }

        @objc func handleOneFingerPan(_ gr: UIPanGestureRecognizer) {
            let t = gr.translation(in: gr.view)
            switch gr.state {
            case .began:
                lastPanTranslation = t
            case .changed:
                let dx = Double(t.x - lastPanTranslation.x) * parent.sensitivity
                let dy = Double(t.y - lastPanTranslation.y) * parent.sensitivity
                lastPanTranslation = t
                if abs(dx) > 0.1 || abs(dy) > 0.1 {
                    parent.onMoveRel(dx, dy)
                }
            case .ended, .cancelled, .failed:
                lastPanTranslation = .zero
            default:
                break
            }
        }

        @objc func handleTwoFingerPan(_ gr: UIPanGestureRecognizer) {
            let t = gr.translation(in: gr.view)
            switch gr.state {
            case .began:
                wheelAccum = 0
            case .changed:
                let deltaY = t.y - wheelAccum
                if abs(deltaY) >= 18 {
                    let steps = Int(deltaY / 18)
                    wheelAccum += CGFloat(steps) * 18
                    parent.onWheel(steps * 120)
                }
            case .ended, .cancelled, .failed:
                wheelAccum = 0
            default:
                break
            }
        }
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
