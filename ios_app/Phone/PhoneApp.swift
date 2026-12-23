import SwiftUI

@main
struct SunbeamApp: App {
    @StateObject private var model = SunbeamModel()
    @StateObject private var voice = VoiceEngine()
    @StateObject private var entitlement = EntitlementManager()
    @StateObject private var updater = UpdateChecker()

    var body: some Scene {
        WindowGroup {
            RemoteDesktopView(model: model, voice: voice, entitlement: entitlement, updater: updater)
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
    case pairManual
    case draftEditor
    case terminal
    case imageUpload
    case macroBoard
    case subscription
    case remoteGuide

    var id: String { rawValue }
}

/// Sunbeam 主控视图：冷调宣雪白 × 哑光石墨黑极简布局
struct RemoteDesktopView: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var voice: VoiceEngine
    @ObservedObject var entitlement: EntitlementManager
    @ObservedObject var updater: UpdateChecker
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
            SunbeamTheme.canvas.ignoresSafeArea()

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
                    pendingSheetAfterDismiss = .subscription
                    activeSheet = nil
                })
                .presentationDetents([.medium, .fraction(0.92)])
                .presentationDragIndicator(.visible)
            case .deviceShelf:
                DeviceShelfSheet(
                    model: model,
                    entitlement: entitlement,
                    onOpenPair: {
                        pendingSheetAfterDismiss = .pair
                        activeSheet = nil
                    },
                    onRequirePremium: {
                        pendingSheetAfterDismiss = .subscription
                        activeSheet = nil
                    }
                )
                .presentationDetents([.medium, .fraction(0.92)])
                .presentationDragIndicator(.visible)
            case .history:
                SentHistorySheet(model: model)
                    .presentationDetents([.medium, .fraction(0.92)])
                    .presentationDragIndicator(.visible)
            case .settings:
                PhoneSettingsSheet(
                    model: model,
                    voice: voice,
                    entitlement: entitlement,
                    updater: updater,
                    onOpenPaywall: {
                        pendingSheetAfterDismiss = .subscription
                        activeSheet = nil
                    },
                    onOpenRemoteGuide: {
                        pendingSheetAfterDismiss = .remoteGuide
                        activeSheet = nil
                    }
                )
                .presentationDetents([.fraction(0.93)])
                .presentationDragIndicator(.visible)
            case .pair:
                PairScannerSheet(
                    model: model,
                    entitlement: entitlement,
                    onRequirePremium: {
                        pendingSheetAfterDismiss = .subscription
                        activeSheet = nil
                    }
                )
                .presentationDetents([.large])
            case .pairManual:
                PairScannerSheet(
                    model: model,
                    entitlement: entitlement,
                    initialManualMode: true,
                    onRequirePremium: {
                        pendingSheetAfterDismiss = .subscription
                        activeSheet = nil
                    }
                )
                .presentationDetents([.large])
            case .draftEditor:
                PromptEditorSheet(model: model)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .terminal:
                TerminalSheet(model: model)
                    .presentationDetents([.fraction(0.88), .large])
                    .presentationDragIndicator(.visible)
            case .imageUpload:
                ImageUploadSheet(
                    model: model,
                    entitlement: entitlement,
                    onRequirePremium: {
                        pendingSheetAfterDismiss = .subscription
                        activeSheet = nil
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            case .macroBoard:
                MacroBoardSheet(model: model, entitlement: entitlement)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .subscription:
                SubscriptionSheet(
                    entitlement: entitlement,
                    onPurchaseSuccess: {
                        pendingSheetAfterDismiss = .remoteGuide
                        activeSheet = nil
                    },
                    onOpenRemoteGuide: {
                        pendingSheetAfterDismiss = .remoteGuide
                        activeSheet = nil
                    }
                )
                .presentationDetents([.fraction(0.92), .large])
                .presentationDragIndicator(.visible)
            case .remoteGuide:
                RemoteSetupGuideSheet(
                    hasPairedHost: model.activeProfile != nil,
                    onOpenNetworkSettings: {
                        pendingSheetAfterDismiss = .settings
                        activeSheet = nil
                    },
                    onOpenPair: {
                        pendingSheetAfterDismiss = .pair
                        activeSheet = nil
                    }
                )
                .presentationDetents([.fraction(0.92), .large])
                .presentationDragIndicator(.visible)
            }
        }
        .task {
            model.syncPremiumAccess(entitlement.isPremium)
            await updater.checkSilentlyIfNeeded()
        }
        .onChange(of: entitlement.isPremium) { _, newValue in
            model.syncPremiumAccess(newValue)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                model.handleAppEnteredBackground()
                entitlement.lockIfNeeded()
            } else if newPhase == .active {
                model.handleAppBecameActive()
                Task {
                    await entitlement.refreshEntitlements()
                }
                if entitlement.isAppLocked {
                    Task { await entitlement.authenticateBiometric() }
                }
            }
        }
    }

    // MARK: - 已连接主控台
    private var connectedStage: some View {
        VStack(spacing: 0) {
            if !fullscreen && !phoneInputActive {
                VStack(spacing: 10) {
                    // 单行极简顶栏
                    HStack(spacing: 2) {
                        SunbeamWordmark()
                        Spacer()
                        topIcon("keyboard", active: manualPadOpen) {
                            withAnimation(.spring(duration: 0.34, bounce: 0.06)) {
                                manualPadOpen.toggle()
                                if manualPadOpen { phoneInputActive = false }
                            }
                        }
                        topIcon("bolt.fill", active: false) {
                            if entitlement.canUse(.macroBoard) {
                                activeSheet = .macroBoard
                            } else {
                                activeSheet = .subscription
                            }
                        }
                        topIcon("terminal", active: false) { activeSheet = .terminal }
                        topIcon("clock.arrow.circlepath", active: false) { activeSheet = .history }
                        topIcon("qrcode.viewfinder", active: false) { activeSheet = .pair }
                        topIcon("gearshape", active: false, showDot: updater.hasUpdate) { activeSheet = .settings }
                    }

                    // 一体化分段状态栏（左侧窗口目标 | 0.5pt 发丝分隔 | 右侧设备状态）
                    HStack(spacing: 0) {
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            activeSheet = .windowPicker
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "macwindow")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(SunbeamTheme.secondary)
                                Text(activeWindowTitle)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(SunbeamTheme.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(SunbeamTheme.secondary.opacity(0.75))
                            }
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Rectangle()
                            .fill(SunbeamTheme.hairline)
                            .frame(width: 0.6, height: 18)

                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            activeSheet = .deviceShelf
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(statusDotColor)
                                    .frame(width: 6.5, height: 6.5)
                                Text(model.activeProfile?.displayName ?? "设备")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(SunbeamTheme.ink)
                                    .lineLimit(1)
                                if let rtt = model.rttMs, model.phase == .connected {
                                    Text("\(rtt)ms")
                                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(rttColor(for: rtt))
                                }
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(SunbeamTheme.secondary.opacity(0.75))
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36, maxHeight: 36)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 10)
            }

            if let notice = model.transientNotice, !fullscreen {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.caption)
                        .foregroundStyle(SunbeamTheme.ink.opacity(0.75))
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(SunbeamTheme.ink)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        model.dismissNotice()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(SunbeamTheme.secondary)
                            .frame(width: 24, height: 24)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }

            if case let .failed(msg) = model.phase, !fullscreen {
                HStack {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(SunbeamTheme.danger)
                        .lineLimit(1)
                    Spacer()
                    Button("重连") {
                        if let p = model.activeProfile {
                            Task { await model.connectHost(p) }
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SunbeamTheme.danger)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(SunbeamTheme.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(SunbeamTheme.danger.opacity(0.2), lineWidth: 0.5)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }

            RemoteStageView(
                model: model,
                manualPadOpen: $manualPadOpen,
                fullscreen: $fullscreen,
                phoneInputActive: phoneInputActive,
                onOpenPhoneInput: {
                    manualPadOpen = false
                    phoneInputActive = true
                },
                onOpenImageUpload: {
                    activeSheet = .imageUpload
                }
            )

            if phoneInputActive {
                QuickInputBar(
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
            } else if !fullscreen && !manualPadOpen {
                VoiceDeckBar(
                    model: model,
                    voice: voice,
                    onEditDraft: { activeSheet = .draftEditor },
                    onSendDraft: {
                        let text = model.draftText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        model.recordHistory(text, kind: .sent)
                        model.sendText(text, submitEnter: model.submitEnter)
                        withAnimation(.spring(duration: 0.36, bounce: 0.06)) {
                            model.updateDraft("")
                        }
                    }
                )
            }
        }
    }

    // MARK: - 未连接首页（iOS 原生极简质感 · 光影品牌标 + 2×2 轻卡片）
    private var unpairedHome: some View {
        let hasDraft = !model.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return ZStack {
            SunbeamBackdrop().ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 2) {
                    SunbeamWordmark()
                    Spacer()
                    topIcon("clock.arrow.circlepath", active: false) { activeSheet = .history }
                    topIcon("qrcode.viewfinder", active: false) { activeSheet = .pair }
                    topIcon("gearshape", active: false, showDot: updater.hasUpdate) { activeSheet = .settings }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)

                Spacer(minLength: 24)

                VStack(spacing: 16) {
                    SunbeamBrandMark(size: 72, animatedShimmer: true)

                    Text("连接你的电脑")
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .tracking(-0.5)
                        .foregroundStyle(SunbeamTheme.ink)
                }
                .frame(maxWidth: .infinity)

                Spacer(minLength: 24)

                VStack(spacing: 12) {
                    if let nearby = model.discovered.first {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            activeSheet = .pairManual
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "desktopcomputer")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(SunbeamTheme.ink)
                                    .frame(width: 34, height: 34)
                                    .background(SunbeamTheme.subtleFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(nearby.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(SunbeamTheme.ink)
                                        .lineLimit(1)
                                    Text("\(nearby.address):\(nearby.port)")
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(SunbeamTheme.secondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(SunbeamTheme.secondary.opacity(0.6))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(SunbeamTheme.hairline, lineWidth: 0.5)
                            )
                            .shadow(color: Color.black.opacity(0.03), radius: 10, x: 0, y: 4)
                        }
                        .buttonStyle(.plain)
                    }

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12),
                        ],
                        spacing: 12
                    ) {
                        homeTile(icon: "qrcode.viewfinder", title: "扫描配对") {
                            activeSheet = .pair
                        }
                        homeTile(icon: "globe", title: "跨网向导") {
                            activeSheet = .remoteGuide
                        }
                        homeTile(icon: "square.and.pencil", title: "离线草稿", showDot: hasDraft) {
                            activeSheet = .draftEditor
                        }
                        homeTile(icon: "clock.arrow.circlepath", title: "发送历史") {
                            activeSheet = .history
                        }
                    }
                }
                .padding(.horizontal, 20)

                Spacer(minLength: 20)

                VStack(spacing: 10) {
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
                            .buttonStyle(SunbeamButtonStyle(primary: true))
                        }
                        Button {
                            activeSheet = .deviceShelf
                        } label: {
                            HStack {
                                Spacer()
                                Text("管理 \(model.hosts.count) 台已配对电脑")
                                Spacer()
                            }
                        }
                        .buttonStyle(SunbeamButtonStyle(primary: false, compact: true))
                    } else {
                        Button {
                            activeSheet = .pair
                        } label: {
                            HStack {
                                Spacer()
                                Label("扫描配对码", systemImage: "qrcode.viewfinder")
                                Spacer()
                            }
                        }
                        .buttonStyle(SunbeamButtonStyle(primary: true))

                        Button {
                            activeSheet = .pairManual
                        } label: {
                            HStack {
                                Spacer()
                                Text("手动连接")
                                Spacer()
                            }
                        }
                        .buttonStyle(SunbeamButtonStyle(primary: false, compact: true))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
        }
    }

    private func homeTile(
        icon: String,
        title: String,
        showDot: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(SunbeamTheme.ink)
                    Spacer()
                    if showDot {
                        Circle()
                            .fill(SunbeamTheme.online)
                            .frame(width: 6.5, height: 6.5)
                            .padding(.top, 2)
                    }
                }

                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(SunbeamTheme.ink)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(SunbeamTheme.hairline, lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.03), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.plain)
    }

    private var statusDotColor: Color {
        switch model.phase {
        case .connected: return SunbeamTheme.online
        case .connecting, .reconnecting: return .orange
        case .disconnected, .failed: return SunbeamTheme.danger
        }
    }

    private func rttColor(for rtt: Int) -> Color {
        if rtt < 80 { return SunbeamTheme.online }
        if rtt <= 250 { return .orange }
        return SunbeamTheme.danger
    }

    private func topIcon(_ name: String, active: Bool, showDot: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: name)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(active ? .white : SunbeamTheme.ink)
                    .frame(width: 30, height: 30)
                    .background(
                        active ? SunbeamTheme.graphite : .clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )

                if showDot {
                    Circle()
                        .fill(SunbeamTheme.danger)
                        .frame(width: 6.5, height: 6.5)
                        .overlay(Circle().stroke(SunbeamTheme.canvas, lineWidth: 1.2))
                        .offset(x: -1, y: 2)
                }
            }
            .frame(width: 34, height: 38)
        }
    }
}
