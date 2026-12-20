import SwiftUI

@main
struct SunbeamApp: App {
    @StateObject private var model = SunbeamModel()
    @StateObject private var voice = VoiceEngine()

    var body: some Scene {
        WindowGroup {
            RemoteDesktopView(model: model, voice: voice)
                .preferredColorScheme(.light)
        }
    }
}

/// 1:1 复刻 Sharkode `RemoteDesktopView`：暖纸主壳 + 顶部双行导航 + 双胶囊 + 视窗舞台 + 底部三形态控制区
struct RemoteDesktopView: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var voice: VoiceEngine

    @State private var manualPadOpen = false
    @State private var phoneInputActive = false
    @State private var phoneInputText = ""
    @State private var fullscreen = false

    @State private var showWindowPicker = false
    @State private var showDeviceShelf = false
    @State private var showHistory = false
    @State private var showSettings = false
    @State private var showPair = false
    @State private var showDraftEditor = false
    @State private var showTerminal = false

    private var activeWindowTitle: String {
        if let w = model.windows.first(where: { $0.id == model.activeTarget }) {
            return w.isDesktop ? "全桌面" : w.title
        }
        return "全桌面"
    }

    var body: some View {
        ZStack {
            Station.paper.ignoresSafeArea()

            if model.activeProfile == nil {
                unpairedHome
            } else {
                connectedStage
            }
        }
        .sheet(isPresented: $showWindowPicker) {
            WindowPickerSheet(model: model)
                .presentationDetents([.medium, .fraction(0.92)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showDeviceShelf) {
            DeviceShelfSheet(model: model, onOpenPair: { showPair = true })
                .presentationDetents([.medium, .fraction(0.92)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showHistory) {
            SentHistorySheet(model: model)
                .presentationDetents([.medium, .fraction(0.92)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSettings) {
            PhoneSettingsSheet(model: model, voice: voice)
                .presentationDetents([.fraction(0.93)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showPair) {
            PairScannerSheet(model: model)
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showDraftEditor) {
            DraftEditorSheet(model: model)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showTerminal) {
            TerminalSheet(model: model)
                .presentationDetents([.fraction(0.88), .large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - 已连接主控台（4 段结构）
    private var connectedStage: some View {
        VStack(spacing: 0) {
            // 1. 顶部双行导航（全屏或系统输入法展开时隐藏）
            if !fullscreen && !phoneInputActive {
                VStack(spacing: 12) {
                    // 第一行：左品牌标 + 右纯图标组（44x44 热区，无底框）
                    HStack(spacing: 0) {
                        StationWordmark()
                        Spacer()
                        topIcon("keyboard", active: manualPadOpen) {
                            withAnimation(.spring(duration: 0.36, bounce: 0.08)) {
                                manualPadOpen.toggle()
                                if manualPadOpen { phoneInputActive = false }
                            }
                        }
                        topIcon("terminal", active: false) { showTerminal = true }
                        topIcon("clock.arrow.circlepath", active: false) { showHistory = true }
                        topIcon("qrcode.viewfinder", active: false) { showPair = true }
                        topIcon("gearshape", active: false) { showSettings = true }
                    }

                    // 第二行：左描边胶囊（窗口选择器）+ 右浅灰胶囊（设备选择器）
                    HStack(spacing: 10) {
                        Button {
                            showWindowPicker = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "macwindow")
                                    .font(.system(size: 16))
                                Text(activeWindowTitle)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Station.ink.opacity(0.55))
                            }
                            .foregroundStyle(Station.ink)
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .overlay(
                                Capsule().stroke(Station.ink.opacity(0.18), lineWidth: 0.75)
                            )
                        }

                        Button {
                            showDeviceShelf = true
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(statusDotColor)
                                    .frame(width: 7, height: 7)
                                Text(model.activeProfile?.displayName ?? "设备")
                                    .font(.system(size: 13, weight: .medium))
                                    .lineLimit(1)
                                if let rtt = model.rttMs, model.phase == .connected {
                                    Text("\(model.activeRoute?.rawValue ?? "LAN") \(rtt)ms")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Station.ink.opacity(0.45))
                                }
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Station.ink.opacity(0.55))
                            }
                            .foregroundStyle(Station.ink)
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .background(Color.black.opacity(0.045), in: Capsule())
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 10)
            }

            if case let .failed(msg) = model.phase, !fullscreen {
                HStack {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(Station.danger)
                        .lineLimit(1)
                    Spacer()
                    Button("重连") {
                        if let p = model.activeProfile {
                            Task { await model.connectHost(p) }
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Station.danger)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Station.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }

            // 2 & 3. 视窗舞台 + 40pt 拖拽把柄 + 微网格 / ManualGlassPad
            DesktopCanvasStage(
                model: model,
                manualPadOpen: $manualPadOpen,
                fullscreen: $fullscreen,
                onOpenPhoneInput: {
                    manualPadOpen = false
                    phoneInputActive = true
                }
            )

            // 4. 底部对讲胶囊 或 贴键盘 PhoneInputBar
            if !fullscreen {
                if phoneInputActive {
                    PhoneInputBar(
                        text: $phoneInputText,
                        submitEnter: model.submitEnter,
                        onSend: { text in
                            model.recordHistory(text, kind: .sent)
                            model.sendText(text, submitEnter: model.submitEnter)
                        },
                        onDismiss: { phoneInputActive = false }
                    )
                } else if !manualPadOpen {
                    RadioControl(
                        model: model,
                        voice: voice,
                        onEditDraft: { showDraftEditor = true },
                        onSendDraft: {
                            let text = model.draftText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !text.isEmpty else { return }
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            model.recordHistory(text, kind: .sent)
                            model.sendText(text, submitEnter: model.submitEnter)
                            withAnimation(.spring(duration: 0.44, bounce: 0.08)) {
                                model.updateDraft("")
                            }
                        }
                    )
                }
            }
        }
    }

    // MARK: - 未连接首页（1:1 复刻 Sharkode 暖纸微网格 + 左下角大标题与漆黑主按钮）
    private var unpairedHome: some View {
        ZStack {
            PreviewGrid().ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 12) {
                    HStack(spacing: 0) {
                        StationWordmark()
                        Spacer()
                        topIcon("clock.arrow.circlepath", active: false) { showHistory = true }
                        topIcon("qrcode.viewfinder", active: false) { showPair = true }
                        topIcon("gearshape", active: false) { showSettings = true }
                    }
                    HStack {
                        Spacer()
                        Button {
                            if model.hosts.isEmpty { showPair = true } else { showDeviceShelf = true }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "desktopcomputer").font(.system(size: 14))
                                Text(model.hosts.isEmpty ? "绑定电脑" : "\(model.hosts.count) 台电脑")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundStyle(Station.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 34)
                            .background(Color.black.opacity(0.045), in: Capsule())
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)

                Spacer()

                VStack(alignment: .leading, spacing: 18) {
                    SunbeamBrandMark(size: 56)

                    Text("绑定你的电脑")
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(Station.ink)

                    Text("局域网与 Tailscale 无服务器直连，离开书桌也能语音遥控桌面。")
                        .font(.subheadline)
                        .foregroundStyle(Station.ink.opacity(0.6))

                    if !model.hosts.isEmpty {
                        ForEach(model.hosts) { h in
                            Button {
                                Task { await model.connectHost(h) }
                            } label: {
                                HStack {
                                    Spacer()
                                    Label("直连 \(h.displayName)", systemImage: "desktopcomputer")
                                    Spacer()
                                }
                            }
                            .buttonStyle(StationKey(primary: true))
                        }
                    } else {
                        Button {
                            showPair = true
                        } label: {
                            HStack {
                                Spacer()
                                Label("扫描绑定码", systemImage: "qrcode.viewfinder")
                                Spacer()
                            }
                        }
                        .buttonStyle(StationKey(primary: true))
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 34)
            }
        }
    }

    private var statusDotColor: Color {
        switch model.phase {
        case .connected: return Station.online
        case .connecting, .reconnecting: return .orange
        case .disconnected, .failed: return Station.danger
        }
    }

    private func topIcon(_ name: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            Image(systemName: name)
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(active ? .white : Station.ink)
                .frame(width: 32, height: 32)
                .background(active ? Station.lacquer : .clear, in: Circle())
                .frame(width: 40, height: 40)
        }
    }
}
