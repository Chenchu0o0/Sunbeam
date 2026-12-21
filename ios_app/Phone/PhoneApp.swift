import SwiftUI

@main
struct SunbeamApp: App {
    @StateObject private var model = SunbeamModel()
    @StateObject private var voice = VoiceEngine()
    @StateObject private var entitlement = EntitlementManager()

    var body: some Scene {
        WindowGroup {
            RemoteDesktopView(model: model, voice: voice, entitlement: entitlement)
                .preferredColorScheme(.light)
        }
    }
}

private enum ActiveSheet: String, Identifiable {
    case windowPicker
    case deviceShelf
    case history
    case settings
    case pair
    case draftEditor
    case terminal
    case imageUpload
    case macroBoard
    case paywall

    var id: String { rawValue }
}

/// 1:1 复刻 Sharkode `RemoteDesktopView`：单一 ActiveSheet 路由 + 暖纸漆黑主壳
struct RemoteDesktopView: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var voice: VoiceEngine
    @ObservedObject var entitlement: EntitlementManager
    @Environment(\.scenePhase) private var scenePhase

    @State private var manualPadOpen = false
    @State private var phoneInputActive = false
    @State private var phoneInputText = ""
    @State private var fullscreen = false

    @State private var activeSheet: ActiveSheet?
    @State private var pendingSheetAfterDismiss: ActiveSheet?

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

            if entitlement.isAppLocked {
                BiometricLockOverlay(entitlement: entitlement)
                    .transition(.opacity)
                    .zIndex(99)
            }
        }
        .sheet(item: $activeSheet, onDismiss: {
            if let next = pendingSheetAfterDismiss {
                pendingSheetAfterDismiss = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    activeSheet = next
                }
            }
        }) { sheet in
            switch sheet {
            case .windowPicker:
                WindowPickerSheet(model: model, entitlement: entitlement, onRequirePremium: {
                    pendingSheetAfterDismiss = .paywall
                    activeSheet = nil
                })
                .presentationDetents([.medium, .fraction(0.92)])
                .presentationDragIndicator(.visible)
            case .deviceShelf:
                DeviceShelfSheet(model: model, onOpenPair: {
                    pendingSheetAfterDismiss = .pair
                    activeSheet = nil
                })
                .presentationDetents([.medium, .fraction(0.92)])
                .presentationDragIndicator(.visible)
            case .history:
                SentHistorySheet(model: model)
                    .presentationDetents([.medium, .fraction(0.92)])
                    .presentationDragIndicator(.visible)
            case .settings:
                PhoneSettingsSheet(model: model, voice: voice, entitlement: entitlement, onOpenPaywall: {
                    pendingSheetAfterDismiss = .paywall
                    activeSheet = nil
                })
                .presentationDetents([.fraction(0.93)])
                .presentationDragIndicator(.visible)
            case .pair:
                PairScannerSheet(model: model)
                    .presentationDetents([.large])
            case .draftEditor:
                DraftEditorSheet(model: model)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .terminal:
                TerminalSheet(model: model)
                    .presentationDetents([.fraction(0.88), .large])
                    .presentationDragIndicator(.visible)
            case .imageUpload:
                ImageUploadSheet(model: model)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .macroBoard:
                MacroBoardSheet(model: model, entitlement: entitlement)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .paywall:
                PaywallSheet(entitlement: entitlement)
                    .presentationDetents([.fraction(0.92), .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                entitlement.lockIfNeeded()
            } else if newPhase == .active {
                model.handleAppBecameActive()
                if entitlement.isAppLocked {
                    Task { await entitlement.authenticateBiometric() }
                }
            }
        }
    }

    // MARK: - 已连接主控台（4 段结构）
    private var connectedStage: some View {
        VStack(spacing: 0) {
            if !fullscreen && !phoneInputActive {
                VStack(spacing: 12) {
                    HStack(spacing: 0) {
                        StationWordmark()
                        Spacer()
                        topIcon("keyboard", active: manualPadOpen) {
                            withAnimation(.spring(duration: 0.36, bounce: 0.08)) {
                                manualPadOpen.toggle()
                                if manualPadOpen { phoneInputActive = false }
                            }
                        }
                        topIcon("bolt.fill", active: false) {
                            if entitlement.canUse(.macroBoard) {
                                activeSheet = .macroBoard
                            } else {
                                activeSheet = .paywall
                            }
                        }
                        topIcon("terminal", active: false) { activeSheet = .terminal }
                        topIcon("clock.arrow.circlepath", active: false) { activeSheet = .history }
                        topIcon("qrcode.viewfinder", active: false) { activeSheet = .pair }
                        topIcon("gearshape", active: false) { activeSheet = .settings }
                    }

                    HStack(spacing: 10) {
                        Button {
                            activeSheet = .windowPicker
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
                            activeSheet = .deviceShelf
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

            if let notice = model.transientNotice, !fullscreen {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(Station.ink)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        model.dismissNotice()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Station.ink.opacity(0.6))
                            .frame(width: 24, height: 24)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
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

            DesktopCanvasStage(
                model: model,
                manualPadOpen: $manualPadOpen,
                fullscreen: $fullscreen,
                onOpenPhoneInput: {
                    manualPadOpen = false
                    phoneInputActive = true
                },
                onOpenImageUpload: {
                    activeSheet = .imageUpload
                }
            )

            if !fullscreen {
                if phoneInputActive {
                    PhoneInputBar(
                        text: $phoneInputText,
                        submitEnter: model.submitEnter,
                        onSend: { text in
                            model.recordHistory(text, kind: .sent)
                            model.sendText(text, submitEnter: model.submitEnter)
                        },
                        onOpenImageUpload: {
                            activeSheet = .imageUpload
                        },
                        onDismiss: { phoneInputActive = false }
                    )
                } else if !manualPadOpen {
                    RadioControl(
                        model: model,
                        voice: voice,
                        onEditDraft: { activeSheet = .draftEditor },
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

    // MARK: - 未连接首页
    private var unpairedHome: some View {
        ZStack {
            PreviewGrid().ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 12) {
                    HStack(spacing: 0) {
                        StationWordmark()
                        Spacer()
                        topIcon("clock.arrow.circlepath", active: false) { activeSheet = .history }
                        topIcon("qrcode.viewfinder", active: false) { activeSheet = .pair }
                        topIcon("gearshape", active: false) { activeSheet = .settings }
                    }
                    HStack {
                        Spacer()
                        Button {
                            if model.hosts.isEmpty {
                                activeSheet = .pair
                            } else {
                                activeSheet = .deviceShelf
                            }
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
                            activeSheet = .pair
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
