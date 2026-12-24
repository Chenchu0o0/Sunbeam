import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 窗口选择器 WindowPickerSheet（搜索、查看主屏幕、隐私幕布、应用窗口）
struct WindowPickerSheet: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var entitlement: EntitlementManager
    let onRequirePremium: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var refreshAngle: Double = 0
    @State private var localNotice: String?

    private var filtered: [RemoteWindow] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return model.windows }
        return model.windows.filter {
            $0.title.lowercased().contains(q) || $0.processName.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let notice = localNotice {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(SunbeamTheme.danger)
                }

                Section("快捷操作") {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        model.startCapture(SunbeamBinary.primaryDesktop)
                        dismiss()
                    } label: {
                        HStack {
                            Label("查看主屏幕（全桌面）", systemImage: "desktopcomputer")
                                .foregroundStyle(SunbeamTheme.ink)
                            Spacer()
                            if model.activeTarget == SunbeamBinary.primaryDesktop {
                                Image(systemName: "checkmark").foregroundStyle(SunbeamTheme.ink)
                            }
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { model.curtainEnabled },
                        set: { next in
                            if next && !entitlement.canUse(.privacyCurtain) {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                onRequirePremium()
                                return
                            }
                            model.setCurtain(next)
                        }
                    )) {
                        HStack(spacing: 6) {
                            Label("隐私幕布", systemImage: "eye.slash")
                                .foregroundStyle(SunbeamTheme.ink)
                            if !entitlement.canUse(.privacyCurtain) {
                                ProBadge()
                            }
                        }
                    }
                    .tint(SunbeamTheme.online)
                    .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.8), trigger: model.curtainEnabled)

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        guard entitlement.canUse(.privacyCurtain) else {
                            onRequirePremium()
                            return
                        }
                        model.lockHostScreen()
                        dismiss()
                    } label: {
                        HStack {
                            Label("远程锁屏", systemImage: "lock.fill")
                                .foregroundStyle(SunbeamTheme.ink)
                            Spacer()
                            if !entitlement.canUse(.privacyCurtain) {
                                ProBadge()
                            }
                        }
                    }

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        guard entitlement.canUse(.clipboardSync) else {
                            onRequirePremium()
                            return
                        }
                        model.pullHostClipboard()
                        dismiss()
                    } label: {
                        HStack {
                            Label("拉取电脑剪贴板到手机", systemImage: "arrow.down.doc")
                                .foregroundStyle(SunbeamTheme.ink)
                            Spacer()
                            if !entitlement.canUse(.clipboardSync) {
                                ProBadge()
                            }
                        }
                    }

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        guard entitlement.canUse(.clipboardSync) else {
                            onRequirePremium()
                            return
                        }
                        if let text = UIPasteboard.general.string, !text.isEmpty {
                            model.pushClipboardToHost(text)
                            dismiss()
                        } else {
                            localNotice = "手机剪贴板暂无文本"
                        }
                    } label: {
                        HStack {
                            Label("推送手机剪贴板到电脑", systemImage: "arrow.up.doc")
                                .foregroundStyle(SunbeamTheme.ink)
                            Spacer()
                            if !entitlement.canUse(.clipboardSync) {
                                ProBadge()
                            }
                        }
                    }

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        localNotice = nil
                        if model.phase == .connected {
                            model.refreshWindows()
                        } else {
                            model.handleAppBecameActive()
                            localNotice = "当前未连接，正在重新连接电脑…"
                        }
                        withAnimation(.easeInOut(duration: 0.45)) {
                            refreshAngle += 360
                        }
                    } label: {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                                .rotationEffect(.degrees(refreshAngle))
                            Text("刷新窗口列表")
                        }
                        .foregroundStyle(SunbeamTheme.ink)
                    }
                }

                Section("应用窗口") {
                    let apps = filtered.filter { !$0.isDesktop }
                    if apps.isEmpty {
                        Text("暂无匹配的应用窗口")
                            .foregroundStyle(SunbeamTheme.ink.opacity(0.45))
                    } else {
                        ForEach(apps) { win in
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                model.startCapture(win.id)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "macwindow")
                                        .font(.system(size: 20))
                                        .foregroundStyle(SunbeamTheme.ink.opacity(0.8))
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(win.title)
                                            .font(.subheadline.weight(win.id == model.activeTarget ? .semibold : .regular))
                                            .foregroundStyle(SunbeamTheme.ink)
                                            .lineLimit(1)
                                        if !win.processName.isEmpty {
                                            Text("\(win.processName) · \(win.width)×\(win.height)")
                                                .font(.caption2)
                                                .foregroundStyle(SunbeamTheme.ink.opacity(0.5))
                                        }
                                    }
                                    Spacer()
                                    if win.id == model.activeTarget {
                                        Image(systemName: "checkmark")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(SunbeamTheme.ink)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SunbeamTheme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                model.refreshWindows()
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            .searchable(text: $query, prompt: "搜索窗口或应用名")
            .navigationTitle("选择窗口")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        UISelectionFeedbackGenerator().selectionChanged()
                        dismiss()
                    }
                    .foregroundStyle(SunbeamTheme.ink)
                }
            }
        }
        .preferredColorScheme(.light)
        .onAppear { model.refreshWindows() }
    }
}

// MARK: - 设备选择器 DeviceShelfSheet
struct DeviceShelfSheet: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var entitlement: EntitlementManager
    let onOpenPair: () -> Void
    let onRequirePremium: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !model.hosts.isEmpty {
                    Section("我的电脑") {
                        ForEach(model.hosts) { host in
                            let active = model.activeProfile?.hostId == host.hostId
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(active && model.phase == .connected ? SunbeamTheme.online : SunbeamTheme.ink.opacity(0.2))
                                    .frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(host.displayName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(SunbeamTheme.ink)
                                        if active {
                                            Text("当前")
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(SunbeamTheme.ink.opacity(0.78))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1.5)
                                                .background(SunbeamTheme.subtleFill, in: Capsule())
                                        }
                                    }
                                    Text(([host.lanIps.first, host.tailscaleIp.map { "TS \($0)" }].compactMap { $0 }).joined(separator: " · "))
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(SunbeamTheme.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(SunbeamTheme.secondary.opacity(0.5))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(active ? SunbeamTheme.graphite.opacity(0.65) : SunbeamTheme.hairline, lineWidth: active ? 1.1 : 0.5)
                            )
                            .shadow(color: Color.black.opacity(0.03), radius: 8, x: 0, y: 3)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                UISelectionFeedbackGenerator().selectionChanged()
                                dismiss()
                                Task { await model.connectHost(host) }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    model.removeHost(host.hostId)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                        }
                    }
                }

                Section {
                    let lockedMultiHost = !entitlement.canUse(.multiHost) && !model.hosts.isEmpty
                    Button {
                        if lockedMultiHost {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onRequirePremium()
                            return
                        }
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: onOpenPair)
                    } label: {
                        HStack(spacing: 6) {
                            Spacer()
                            Label("扫描二维码绑定新电脑", systemImage: "qrcode.viewfinder")
                                .font(.headline)
                            if lockedMultiHost {
                                Text("PRO")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(SunbeamTheme.ink)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(SunbeamButtonStyle(primary: true))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                } footer: {
                    if !entitlement.canUse(.multiHost) && !model.hosts.isEmpty {
                        Text("普通版支持绑定 1 台电脑，删除旧设备可更换，或升级 Premium 无限绑定。")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SunbeamTheme.canvas)
            .navigationTitle("设备")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.foregroundStyle(SunbeamTheme.ink)
                }
            }
        }
        .preferredColorScheme(.light)
    }
}

// MARK: - 指令记录 SentHistorySheet
struct SentHistorySheet: View {
    @ObservedObject var model: SunbeamModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var items: [SentEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return model.history }
        return model.history.filter { $0.text.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if items.isEmpty {
                    Text("暂无指令记录")
                        .foregroundStyle(SunbeamTheme.ink.opacity(0.45))
                } else {
                    ForEach(items) { item in
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            model.updateDraft(item.text)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                Text(item.text)
                                    .font(.subheadline)
                                    .foregroundStyle(SunbeamTheme.ink)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                                HStack {
                                    Text(item.kind.rawValue)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(SunbeamTheme.secondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(SunbeamTheme.subtleFill, in: Capsule())
                                    Spacer()
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(SunbeamTheme.hairline, lineWidth: 0.5)
                            )
                            .shadow(color: Color.black.opacity(0.025), radius: 7, x: 0, y: 2)
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) {
                                model.deleteHistory(item.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SunbeamTheme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .searchable(text: $query, prompt: "搜索已发送或已清除草稿")
            .navigationTitle("指令记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !model.history.isEmpty {
                        Button("清空", role: .destructive) { model.clearHistory() }
                            .foregroundStyle(SunbeamTheme.danger)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.foregroundStyle(SunbeamTheme.ink)
                }
            }
        }
        .preferredColorScheme(.light)
    }
}

// MARK: - 设置 Sheet PhoneSettingsSheet（精密工坊 · Bento 卡片风）
struct PhoneSettingsSheet: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var voice: VoiceEngine
    @ObservedObject var entitlement: EntitlementManager
    @ObservedObject var updater: UpdateChecker
    let onOpenPaywall: () -> Void
    let onOpenRemoteGuide: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var showUpdateSheet = false

    private var connectionDotColor: Color {
        switch model.phase {
        case .connected: return SunbeamTheme.online
        case .connecting, .reconnecting: return .orange
        case .disconnected, .failed: return SunbeamTheme.danger
        }
    }

    private var networkHeadline: String {
        if model.phase == .connected, let rtt = model.rttMs {
            return "\(rtt) ms"
        }
        switch model.phase {
        case .connected: return "已连接"
        case .connecting: return "连接中"
        case .reconnecting: return "重连中"
        case .disconnected: return "未连接"
        case .failed: return "失败"
        }
    }

    private var networkSubline: String {
        model.activeRoute?.rawValue ?? "点击诊断线路"
    }

    private func isNotifyConfigured(for profile: HostProfile) -> Bool {
        let hasBark = !(profile.barkUrl?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasNtfy = !(profile.ntfyUrl?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return hasBark || hasNtfy
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. 顶部晴束光晕黑卡 / 已订阅陶瓷卡
                    premiumHeaderCard

                    // 2. 双列 Bento 瓷砖：连接与推送
                    if let profile = model.activeProfile {
                        VStack(alignment: .leading, spacing: 8) {
                            sectionHeader("连接与推送")
                            HStack(spacing: 10) {
                                NavigationLink {
                                    HostNetworkDetailView(
                                        model: model,
                                        entitlement: entitlement,
                                        profile: profile,
                                        onOpenPaywall: onOpenPaywall,
                                        onOpenRemoteGuide: onOpenRemoteGuide
                                    )
                                } label: {
                                    bentoTile(
                                        icon: "globe",
                                        title: "主机网络",
                                        headline: networkHeadline,
                                        headlineMonospaced: model.phase == .connected && model.rttMs != nil,
                                        subline: networkSubline,
                                        dotColor: connectionDotColor,
                                        showChevron: false
                                    )
                                }
                                .buttonStyle(.plain)

                                let configured = isNotifyConfigured(for: profile)
                                NavigationLink {
                                    NotifySettingsDetailView(model: model, profile: profile)
                                } label: {
                                    bentoTile(
                                        icon: "bell",
                                        title: "消息推送",
                                        headline: configured ? "已启用" : "未配置",
                                        headlineMonospaced: false,
                                        subline: "Bark / ntfy",
                                        dotColor: nil,
                                        showChevron: true
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 3. 显示与操控（无行首灰方块 + 自研细轨滑块与切换条）
                    VStack(alignment: .leading, spacing: 8) {
                        sectionHeader(model.activeProfile != nil ? "显示与操控" : "隐私保护")

                        VStack(spacing: 0) {
                            if let profile = model.activeProfile {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 8) {
                                        rowIcon("rectangle.on.rectangle")
                                        Text("画面清晰度")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(SunbeamTheme.ink)
                                        Spacer()
                                        Text(profile.quality.subtitle)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(SunbeamTheme.secondary)
                                    }

                                    SunbeamSegmentedControl(
                                        options: VideoQuality.allCases.map { q in
                                            (q, q.label, q == .ultra && !entitlement.canUse(.ultraQuality))
                                        },
                                        selection: Binding(
                                            get: { profile.quality },
                                            set: { q in
                                                if q == .ultra && !entitlement.canUse(.ultraQuality) {
                                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                                    onOpenPaywall()
                                                    return
                                                }
                                                var next = profile
                                                next.quality = q
                                                model.updateProfile(next)
                                                model.startCapture(model.activeTarget, quality: q)
                                            }
                                        )
                                    )
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 13)

                                rowDivider

                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 8) {
                                        rowIcon("hand.draw")
                                        Text("触摸板灵敏度")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(SunbeamTheme.ink)
                                        Spacer()
                                        HStack(spacing: 6) {
                                            stepButton("minus") {
                                                let next = max(0.8, ((model.touchpadSensitivity - 0.1) * 10).rounded() / 10)
                                                model.touchpadSensitivity = next
                                            }
                                            Text(String(format: "%.1f×", model.touchpadSensitivity))
                                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(SunbeamTheme.ink)
                                                .frame(minWidth: 36)
                                            stepButton("plus") {
                                                let next = min(3.5, ((model.touchpadSensitivity + 0.1) * 10).rounded() / 10)
                                                model.touchpadSensitivity = next
                                            }
                                        }
                                    }

                                    SunbeamPrecisionSlider(
                                        value: $model.touchpadSensitivity,
                                        range: 0.8...3.5,
                                        step: 0.1
                                    )
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 13)

                                rowDivider

                                Toggle(isOn: Binding(
                                    get: { model.keepAwake },
                                    set: { next in
                                        if next && !entitlement.canUse(.keepAwake) {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            onOpenPaywall()
                                            return
                                        }
                                        model.setKeepAwake(next)
                                    }
                                )) {
                                    HStack(spacing: 8) {
                                        rowIcon("sun.max")
                                        Text("防止电脑自动息屏")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(SunbeamTheme.ink)
                                        if !entitlement.canUse(.keepAwake) {
                                            ProBadge()
                                        }
                                    }
                                }
                                .tint(SunbeamTheme.online)
                                .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.8), trigger: model.keepAwake)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)

                                rowDivider
                            }

                            Toggle(isOn: Binding(
                                get: { entitlement.biometricLockEnabled },
                                set: { next in
                                    if next && !entitlement.canUse(.biometricLock) {
                                        onOpenPaywall()
                                        return
                                    }
                                    entitlement.setBiometricLock(next)
                                }
                            )) {
                                HStack(spacing: 8) {
                                    rowIcon("faceid")
                                    Text("Face ID 应用锁")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(SunbeamTheme.ink)
                                    if !entitlement.canUse(.biometricLock) {
                                        ProBadge()
                                    }
                                }
                            }
                            .tint(SunbeamTheme.online)
                            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.8), trigger: entitlement.biometricLockEnabled)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                        }
                        .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                        )
                    }

                    // 4. 语音听写（零双层套框，严格只显示「中文」与「English」）
                    VStack(alignment: .leading, spacing: 8) {
                        sectionHeader("语音听写")
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                rowIcon("waveform")
                                Text("听写语言")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(SunbeamTheme.ink)
                            }
                            SunbeamSegmentedControl(
                                options: [("zh_CN", "中文", false), ("en_US", "English", false)],
                                selection: $voice.localeId
                            )
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 13)
                        .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                        )
                    }

                    // 5. 软件更新极简单行卡
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        if updater.hasUpdate {
                            showUpdateSheet = true
                        } else {
                            Task {
                                await updater.checkManually()
                                if updater.hasUpdate {
                                    showUpdateSheet = true
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            rowIcon("arrow.triangle.2.circlepath")
                            Text("检查更新")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(SunbeamTheme.ink)
                            Spacer()
                            updateStatusTrailing
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 50)
                        .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                        )
                    }
                    .buttonStyle(.plain)

                    // 6. 底部居中品牌落款与法律链接
                    VStack(spacing: 8) {
                        SunbeamBrandMark(size: 26)
                        Text("Sunbeam · v\(updater.currentVersion) (\(updater.currentBuild))")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(SunbeamTheme.secondary.opacity(0.85))
                        HStack(spacing: 12) {
                            Link("使用条款", destination: SunbeamLegal.termsURL)
                            Text("·").foregroundStyle(SunbeamTheme.secondary.opacity(0.5))
                            Link("隐私政策", destination: SunbeamLegal.privacyURL)
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(SunbeamTheme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, 22)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            .background(SunbeamTheme.canvas)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SunbeamTheme.ink)
                }
            }
        }
        .preferredColorScheme(.light)
        .sheet(isPresented: $showUpdateSheet) {
            if let info = updater.availableUpdate {
                AppUpdateSheet(info: info, currentVersion: updater.currentVersion)
                    .presentationDetents([.fraction(0.46), .medium])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    @ViewBuilder
    private var premiumHeaderCard: some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            onOpenPaywall()
        } label: {
            if entitlement.isPremium {
                HStack(spacing: 12) {
                    SunbeamBrandMark(size: 38)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(SunbeamTheme.online)
                                .frame(width: 6, height: 6)
                            Text("Sunbeam Premium")
                                .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(SunbeamTheme.ink)
                        }
                        Text(entitlement.subscriptionStatusText ?? "已解锁全部进阶能力")
                            .font(.caption)
                            .foregroundStyle(SunbeamTheme.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SunbeamTheme.secondary.opacity(0.6))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 15)
                .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                )
            } else {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(SunbeamTheme.graphite)

                    // 左上 30° 极淡斜向光束微晕（呼应 Sunbeam 品牌标）
                    LinearGradient(
                        colors: [Color.white.opacity(0.11), Color.white.opacity(0.03), .clear],
                        startPoint: .topLeading,
                        endPoint: UnitPoint(x: 0.72, y: 0.85)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("SUNBEAM PREMIUM")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .tracking(1.3)
                                .foregroundStyle(Color.white.opacity(0.56))
                            Text("解锁全部进阶能力")
                                .font(.system(size: 17.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                            Text("月付首 7 天免费试用 · 解锁跨网、2K 原画等进阶能力")
                                .font(.caption)
                                .foregroundStyle(Color.white.opacity(0.68))
                        }

                        Spacer(minLength: 4)

                        Text("查看方案")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(SunbeamTheme.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.white, in: Capsule())
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.09), radius: 12, y: 4)
            }
        }
        .buttonStyle(.plain)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .tracking(0.3)
            .foregroundStyle(SunbeamTheme.secondary)
            .padding(.leading, 4)
    }

    private func rowIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14.5, weight: .regular))
            .foregroundStyle(SunbeamTheme.ink.opacity(0.8))
            .frame(width: 20)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(SunbeamTheme.hairline)
            .frame(height: 0.5)
            .padding(.leading, 42)
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(SunbeamTheme.ink)
                .frame(width: 22, height: 22)
                .background(SunbeamTheme.canvas, in: Circle())
                .overlay(Circle().stroke(SunbeamTheme.hairline, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    private func bentoTile(
        icon: String,
        title: String,
        headline: String,
        headlineMonospaced: Bool,
        subline: String,
        dotColor: Color?,
        showChevron: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(SunbeamTheme.secondary)
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SunbeamTheme.secondary)
                }
                Spacer()
                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                } else if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(SunbeamTheme.secondary.opacity(0.55))
                }
            }

            Spacer(minLength: 10)

            Text(headline)
                .font(
                    headlineMonospaced
                        ? .system(size: 20, weight: .semibold, design: .monospaced)
                        : .system(size: 18, weight: .semibold, design: .rounded)
                )
                .foregroundStyle(SunbeamTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(subline)
                .font(.system(size: 11))
                .foregroundStyle(SunbeamTheme.secondary)
                .padding(.top, 2)
                .lineLimit(1)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
        )
        .shadow(color: .black.opacity(0.025), radius: 6, y: 2)
    }

    @ViewBuilder
    private var updateStatusTrailing: some View {
        switch updater.state {
        case .idle:
            HStack(spacing: 5) {
                Text("v\(updater.currentVersion)")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(SunbeamTheme.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(SunbeamTheme.secondary.opacity(0.55))
            }
        case .checking:
            ProgressView()
                .controlSize(.small)
        case .upToDate:
            Text("已是最新")
                .font(.caption.weight(.medium))
                .foregroundStyle(SunbeamTheme.online)
        case .available(let info):
            Text("新版本 v\(info.latestVersion)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(SunbeamTheme.danger, in: Capsule())
        case .failed(let msg):
            Text(msg)
                .font(.caption2)
                .foregroundStyle(SunbeamTheme.danger)
                .lineLimit(1)
        }
    }
}

/// 自研极简切换轨（避免系统双层套框，哑光石墨黑选中滑块）
private struct SunbeamSegmentedControl<Value: Hashable>: View {
    let options: [(Value, String, Bool)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let active = selection == option.0
                let showProBadge = option.2
                Button {
                    guard !active else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.spring(duration: 0.24, bounce: 0.04)) {
                        selection = option.0
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(option.1)
                            .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? .white : SunbeamTheme.ink.opacity(0.75))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        if showProBadge {
                            Text("PRO")
                                .font(.system(size: 7.5, weight: .bold, design: .rounded))
                                .foregroundStyle(active ? SunbeamTheme.ink : .white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1.5)
                                .background(
                                    active ? Color.white : SunbeamTheme.graphite,
                                    in: RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                )
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background(
                        active ? SunbeamTheme.graphite : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(SunbeamTheme.canvas, in: RoundedRectangle(cornerRadius: 10.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                .stroke(SunbeamTheme.hairline, lineWidth: 0.5)
        )
    }
}

/// 自研极简精密细轨滑块（替代笨重系统大白球 Slider）
private struct SunbeamPrecisionSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    private var ratio: CGFloat {
        let span = max(0.0001, range.upperBound - range.lowerBound)
        return CGFloat(min(1, max(0, (value - range.lowerBound) / span)))
    }

    var body: some View {
        GeometryReader { geo in
            let trackW = max(1, geo.size.width)
            let thumbSize: CGFloat = 16
            let usableW = max(1, trackW - thumbSize)
            let thumbX = ratio * usableW

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(SunbeamTheme.subtleFill)
                    .frame(height: 4)

                Capsule()
                    .fill(SunbeamTheme.graphite)
                    .frame(width: max(4, thumbX + thumbSize * 0.5), height: 4)

                Circle()
                    .fill(SunbeamTheme.graphite)
                    .frame(width: thumbSize, height: thumbSize)
                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                    .shadow(color: .black.opacity(0.14), radius: 3, y: 1)
                    .offset(x: thumbX)
            }
            .frame(height: 24)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let norm = min(1, max(0, (v.location.x - thumbSize * 0.5) / usableW))
                        let raw = range.lowerBound + Double(norm) * (range.upperBound - range.lowerBound)
                        let stepped = ((raw / step).rounded() * step)
                        let clamped = min(range.upperBound, max(range.lowerBound, stepped))
                        if abs(clamped - value) >= step * 0.5 {
                            value = clamped
                        }
                    }
            )
        }
        .frame(height: 24)
    }
}

// MARK: - 二级设置页：主机网络与线路
private struct HostNetworkDetailView: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var entitlement: EntitlementManager
    let profile: HostProfile
    let onOpenPaywall: () -> Void
    let onOpenRemoteGuide: () -> Void

    @State private var lanIpsText = ""
    @State private var tailscaleText = ""
    @State private var customHostText = ""

    private var tailscalePathLabel: String? {
        guard let info = model.tailscaleRouteInfo, !info.isEmpty else { return nil }
        if info == "direct" { return "P2P 直连" }
        if info == "stopped" { return "电脑端未开启" }
        if info.hasPrefix("relay:") {
            let region = info.replacingOccurrences(of: "relay:", with: "")
            return "中继（\(region)）"
        }
        return info
    }

    private var connectionStateLabel: String {
        switch model.phase {
        case .connected:
            if let rtt = model.rttMs {
                return "已连接（\(rtt)ms）"
            }
            return "已连接"
        case .connecting:
            return "连接中…"
        case .reconnecting:
            return "重连中…"
        case .disconnected:
            return "未连接"
        case .failed(let msg):
            return "失败：\(msg)"
        }
    }

    private var trimmedTailscaleIP: String {
        tailscaleText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        List {
            Section("当前连接状态") {
                LabeledContent("连接状态", value: connectionStateLabel)
                LabeledContent("当前线路", value: model.activeRoute?.rawValue ?? "未连接")
                if let tsPath = tailscalePathLabel {
                    LabeledContent("Tailscale 路径") {
                        Text(tsPath)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(
                                tsPath == "P2P 直连"
                                    ? SunbeamTheme.online
                                    : (tsPath == "电脑端未开启" ? SunbeamTheme.danger : .orange)
                            )
                    }
                }
                LabeledContent("主机权限", value: model.hostElevated ? "管理员（可控提权窗口）" : "普通权限")
                LabeledContent("LAN", value: profile.lanIps.isEmpty ? "无" : profile.lanIps.joined(separator: ", "))
                LabeledContent("端口", value: "\(profile.port)")
                if let err = model.lastConnectionError, model.phase != .connected {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("最近错误")
                            .font(.caption2)
                            .foregroundStyle(SunbeamTheme.secondary)
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(SunbeamTheme.danger)
                    }
                    .padding(.vertical, 2)
                }
            }
            .listRowBackground(SunbeamTheme.surface)

            if model.isDiagnosingRoutes || !model.routeDiagnostics.isEmpty {
                Section("线路测速诊断") {
                    if model.isDiagnosingRoutes {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在并发测速全部候选线路…")
                                .font(.caption)
                                .foregroundStyle(SunbeamTheme.secondary)
                        }
                    } else {
                        ForEach(model.routeDiagnostics) { item in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(item.endpoint.kind.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(SunbeamTheme.ink)
                                    Text(item.endpoint.address)
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(SunbeamTheme.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                if let rtt = item.rttMs {
                                    Text("\(rtt)ms")
                                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                                        .foregroundStyle(SunbeamTheme.online)
                                } else {
                                    Text(item.errorMessage ?? "不可达")
                                        .font(.caption2)
                                        .foregroundStyle(SunbeamTheme.danger)
                                        .multilineTextAlignment(.trailing)
                                }
                            }
                            .padding(.vertical, 1.5)
                        }
                    }
                }
                .listRowBackground(SunbeamTheme.surface)
            }

            Section("局域网地址（可选手动修改）") {
                TextField("多个 IP 用逗号分隔，如 192.168.1.10", text: $lanIpsText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.numbersAndPunctuation)
            }
            .listRowBackground(SunbeamTheme.surface)

            if entitlement.canUse(.remoteWAN) {
                Section("远程直连地址") {
                    TextField("Tailscale IP（如 100.x.y.z，可选）", text: $tailscaleText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("域名、IP:端口 或 https://...", text: $customHostText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .listRowBackground(SunbeamTheme.surface)

                Section {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        onOpenRemoteGuide()
                    } label: {
                        HStack {
                            Label("查看跨网连接配置教程", systemImage: "book.closed")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(SunbeamTheme.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(SunbeamTheme.secondary.opacity(0.6))
                        }
                    }
                }
                .listRowBackground(SunbeamTheme.surface)
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "globe")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(SunbeamTheme.ink)
                            Text("跨网远程直连")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(SunbeamTheme.ink)
                            ProBadge()
                        }
                        Text("普通版支持同一局域网（Wi-Fi / 热点）永久免费直连。升级 Premium 可解锁 5G / 外网 Tailscale 与自定义域名直连，并附 4 步极简配置教程。")
                            .font(.caption)
                            .foregroundStyle(SunbeamTheme.secondary)
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onOpenPaywall()
                        } label: {
                            HStack {
                                Spacer()
                                Text("升级解锁跨网直连")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                            }
                        }
                        .buttonStyle(SunbeamButtonStyle(primary: true, compact: true))
                        .padding(.top, 2)
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(SunbeamTheme.surface)
            }

            Section("证书指纹") {
                Text(profile.fingerprint)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(SunbeamTheme.secondary)
            }
            .listRowBackground(SunbeamTheme.surface)

            Section {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    let next = buildUpdatedProfile()
                    model.updateProfile(next)
                    Task { await model.diagnoseAndConnect(next) }
                } label: {
                    HStack(spacing: 8) {
                        Spacer()
                        if model.isDiagnosingRoutes {
                            ProgressView().tint(.white)
                        } else {
                            Text("保存地址并重新测速")
                                .font(.headline)
                        }
                        Spacer()
                    }
                }
                .buttonStyle(SunbeamButtonStyle(primary: true))
                .disabled(model.isDiagnosingRoutes)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 4, trailing: 0))

                if entitlement.canUse(.remoteWAN) && !trimmedTailscaleIP.isEmpty {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        let next = buildUpdatedProfile()
                        model.updateProfile(next)
                        let tsEp = HostEndpoint(
                            address: trimmedTailscaleIP,
                            port: next.port,
                            kind: .tailscale
                        )
                        Task { await model.connectDirectly(next, endpoint: tsEp) }
                    } label: {
                        HStack {
                            Spacer()
                            Text("强制通过 Tailscale 直连")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                        }
                    }
                    .buttonStyle(SunbeamButtonStyle(primary: false, compact: true))
                    .disabled(model.isDiagnosingRoutes)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 6, trailing: 0))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(SunbeamTheme.canvas)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("主机网络与线路")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            lanIpsText = profile.lanIps.joined(separator: ", ")
            tailscaleText = profile.tailscaleIp ?? ""
            customHostText = profile.customHost ?? ""
        }
    }

    private func buildUpdatedProfile() -> HostProfile {
        var next = profile
        let parsedLan = lanIpsText
            .split(whereSeparator: { $0 == "," || $0 == "，" || $0 == " " || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var uniqueLan: [String] = []
        for ip in parsedLan where !uniqueLan.contains(ip) {
            uniqueLan.append(ip)
        }
        next.lanIps = uniqueLan
        let ts = trimmedTailscaleIP
        next.tailscaleIp = ts.isEmpty ? nil : ts
        let c = customHostText.trimmingCharacters(in: .whitespacesAndNewlines)
        next.customHost = c.isEmpty ? nil : c
        return next
    }
}

// MARK: - 二级设置页：免服务器推送
private struct NotifySettingsDetailView: View {
    @ObservedObject var model: SunbeamModel
    let profile: HostProfile

    @State private var barkText = ""
    @State private var ntfyText = ""

    var body: some View {
        List {
            Section("推送通道（Bark / ntfy）") {
                TextField("Bark Key 或完整 URL", text: $barkText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("ntfy Topic URL（可选）", text: $ntfyText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .listRowBackground(SunbeamTheme.surface)

            Section {
                HStack(spacing: 10) {
                    Button("保存并下发") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        model.updateNotifyConfig(
                            barkUrl: barkText.trimmingCharacters(in: .whitespacesAndNewlines),
                            ntfyUrl: ntfyText.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                    }
                    .buttonStyle(SunbeamButtonStyle(primary: true, compact: true))

                    Button("测试推送") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        model.sendNotifyTest()
                    }
                    .buttonStyle(SunbeamButtonStyle(primary: false, compact: true))
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

                if let fb = model.notifyFeedback {
                    Text(fb)
                        .font(.caption)
                        .foregroundStyle(SunbeamTheme.secondary)
                        .listRowBackground(Color.clear)
                }
            } footer: {
                Text("桌面端在检测到终端长时间静默且无活跃客户端时，会异步直推通知到你的 iPhone。")
            }
        }
        .scrollContentBackground(.hidden)
        .background(SunbeamTheme.canvas)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("免服务器推送")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            barkText = profile.barkUrl ?? ""
            ntfyText = profile.ntfyUrl ?? ""
        }
    }
}

// MARK: - 发现新版本弹窗
private struct AppUpdateSheet: View {
    let info: AppUpdateInfo
    let currentVersion: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    SunbeamBrandMark(size: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("发现新版本 v\(info.latestVersion)")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(SunbeamTheme.ink)
                        Text("当前版本 v\(currentVersion) · 来源：\(info.sourceLabel)")
                            .font(.caption)
                            .foregroundStyle(SunbeamTheme.secondary)
                    }
                }

                ScrollView {
                    Text(info.releaseNotes)
                        .font(.subheadline)
                        .foregroundStyle(SunbeamTheme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                )

                Link(destination: info.downloadURL) {
                    HStack {
                        Spacer()
                        Text("前往更新")
                            .font(.headline)
                        Spacer()
                    }
                }
                .buttonStyle(SunbeamButtonStyle(primary: true))
            }
            .padding(20)
            .background(SunbeamTheme.canvas)
            .navigationTitle("软件更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("稍后") { dismiss() }
                        .foregroundStyle(SunbeamTheme.ink)
                }
            }
        }
        .preferredColorScheme(.light)
    }
}

// MARK: - 扫码配对与手动/mDNS 指纹核对 PairScannerSheet
struct PairScannerSheet: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var entitlement: EntitlementManager
    let onRequirePremium: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var manualMode: Bool

    init(
        model: SunbeamModel,
        entitlement: EntitlementManager,
        initialManualMode: Bool = false,
        onRequirePremium: @escaping () -> Void
    ) {
        self.model = model
        self.entitlement = entitlement
        self.onRequirePremium = onRequirePremium
        _manualMode = State(initialValue: initialManualMode)
    }
    @State private var address = ""
    @State private var port = "9420"
    @State private var pin = ""
    @State private var busy = false
    @State private var errorMsg: String?
    @State private var scanStatus: String?
    @State private var pairTask: Task<Void, Never>?
    @State private var scannerResetToken = 0
    @State private var probeResult: HostProbeInfo?
    @State private var scannedOnce = false

    var body: some View {
        NavigationStack {
            Group {
                if manualMode {
                    List {
                        if let err = errorMsg {
                            Text(err).font(.footnote).foregroundStyle(SunbeamTheme.danger)
                        }

                        if !model.discovered.isEmpty {
                            Section("附近局域网（mDNS）") {
                                ForEach(model.discovered) { item in
                                    Button {
                                        address = item.address
                                        port = "\(item.port)"
                                        startProbe()
                                    } label: {
                                        HStack {
                                            Label(item.name, systemImage: "desktopcomputer")
                                                .foregroundStyle(SunbeamTheme.ink)
                                            Spacer()
                                            Text("\(item.address):\(item.port)")
                                                .font(.caption)
                                                .foregroundStyle(SunbeamTheme.ink.opacity(0.5))
                                        }
                                    }
                                }
                            }
                        }

                        Section("手动输入 IP / Tailscale") {
                            TextField("192.168.1.10 或 100.x.y.z", text: $address)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("端口（默认 9420）", text: $port)
                                .keyboardType(.numberPad)
                            Button {
                                startProbe()
                            } label: {
                                HStack {
                                    Spacer()
                                    if busy { ProgressView().tint(.white) } else { Text("核对指纹并配对") }
                                    Spacer()
                                }
                            }
                            .buttonStyle(SunbeamButtonStyle(primary: true, compact: true))
                            .disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty)
                            .listRowBackground(Color.clear)
                        }

                        if let probe = probeResult {
                            Section("核对电脑端证书指纹与 6 位 PIN") {
                                Text("\(probe.hostName) (\(probe.hostId))")
                                    .font(.subheadline.weight(.semibold))
                                Text(probe.fingerprint)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(SunbeamTheme.ink.opacity(0.7))
                                TextField("输入电脑上的 6 位 PIN", text: $pin)
                                    .keyboardType(.numberPad)
                                Button("信任指纹并完成配对") {
                                    claimManual(probe)
                                }
                                .buttonStyle(SunbeamButtonStyle(primary: true, compact: true))
                                .disabled(busy || pin.trimmingCharacters(in: .whitespaces).count != 6)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .background(SunbeamTheme.canvas)
                    .scrollDismissesKeyboard(.interactively)
                } else {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        QRScannerRepresentable(resetToken: scannerResetToken) { raw in
                            handleScan(raw)
                        }
                        .ignoresSafeArea()

                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(busy ? SunbeamTheme.online : Color.white, lineWidth: busy ? 2.5 : 2)
                            .frame(width: 220, height: 220)
                            .opacity(busy ? 0.45 : 1)

                        if busy {
                            VStack(spacing: 12) {
                                ProgressView()
                                    .tint(.white)
                                    .scaleEffect(1.15)
                                Text(scanStatus ?? "正在连接主机…")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.center)
                                Button("取消") {
                                    cancelPairing()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.18), in: Capsule())
                            }
                            .padding(.horizontal, 22)
                            .padding(.vertical, 18)
                            .frame(maxWidth: 280)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.white.opacity(0.18), lineWidth: 0.6)
                            )
                        }

                        VStack {
                            Spacer()
                            if let err = errorMsg, !busy {
                                VStack(spacing: 10) {
                                    Text(err)
                                        .font(.footnote)
                                        .foregroundStyle(.white)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(SunbeamTheme.danger, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    HStack(spacing: 10) {
                                        Button("重新扫码") {
                                            resumeCameraScan()
                                        }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(Color.white.opacity(0.22), in: Capsule())

                                        Button("改用手动输入") {
                                            manualMode = true
                                            errorMsg = nil
                                        }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(Color.white, in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 20)
                                .padding(.bottom, 10)
                            }
                            VStack(spacing: 4) {
                                Text("在 Windows 上运行 sunbeam-host.exe")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text("扫描终端二维码（或按 q 在浏览器打开高清二维码）")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .padding(.horizontal, 20)
                            .padding(.bottom, 24)
                        }
                    }
                }
            }
            .navigationTitle(manualMode ? "手动 / 局域网配对" : "扫描配对码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(manualMode ? SunbeamTheme.ink : .white)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(manualMode ? "扫码" : "手动输入") {
                        manualMode.toggle()
                        errorMsg = nil
                    }
                    .foregroundStyle(manualMode ? SunbeamTheme.ink : .white)
                }
            }
        }
        .preferredColorScheme(manualMode ? .light : .dark)
        .onAppear { model.startMdnsDiscovery() }
    }

    private func handleScan(_ raw: String) {
        guard !busy, !scannedOnce else { return }
        guard let payload = PairingPayload.parse(raw) else {
            errorMsg = "非有效的 Sunbeam 配对二维码"
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if !busy && !scannedOnce {
                    errorMsg = nil
                    scannerResetToken += 1
                }
            }
            return
        }
        let existingIds = model.hosts.map(\.hostId)
        if !entitlement.canBindHost(hostId: payload.hostId, existingHostIds: existingIds) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onRequirePremium()
            return
        }
        scannedOnce = true
        busy = true
        errorMsg = nil
        scanStatus = "已识别「\(payload.hostName)」· 正在准备探测…"
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pairTask?.cancel()
        pairTask = Task { @MainActor in
            do {
                try await model.pairFromPayload(payload) { msg in
                    scanStatus = msg
                }
                guard !Task.isCancelled else { return }
                busy = false
                scanStatus = nil
                dismiss()
            } catch is CancellationError {
                busy = false
                scanStatus = nil
                scannedOnce = false
            } catch {
                guard !Task.isCancelled else { return }
                errorMsg = "配对失败：\(error.localizedDescription)"
                scanStatus = nil
                scannedOnce = false
                busy = false
            }
        }
    }

    private func cancelPairing() {
        pairTask?.cancel()
        pairTask = nil
        busy = false
        scanStatus = nil
        scannedOnce = false
        errorMsg = nil
        scannerResetToken += 1
    }

    private func resumeCameraScan() {
        errorMsg = nil
        scanStatus = nil
        scannedOnce = false
        busy = false
        scannerResetToken += 1
    }

    private func startProbe() {
        let addr = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !entitlement.canUse(.remoteWAN) && isTailscaleIP(addr) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onRequirePremium()
            return
        }
        let p = Int(port) ?? 9420
        busy = true
        errorMsg = nil
        Task {
            do {
                probeResult = try await model.probeHost(address: addr, port: p)
            } catch {
                errorMsg = "无法连接主机：\(error.localizedDescription)"
            }
            busy = false
        }
    }

    private func claimManual(_ probe: HostProbeInfo) {
        let existingIds = model.hosts.map(\.hostId)
        if !entitlement.canBindHost(hostId: probe.hostId, existingHostIds: existingIds) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onRequirePremium()
            return
        }
        let addr = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = Int(port) ?? 9420
        busy = true
        errorMsg = nil
        Task {
            do {
                let profile = try await model.claimPairing(
                    address: addr,
                    port: p,
                    pin: pin,
                    expectedFingerprint: probe.fingerprint
                )
                await model.connectHost(profile)
                dismiss()
            } catch {
                errorMsg = "配对失败：\(error.localizedDescription)"
            }
            busy = false
        }
    }
}

/// 原生 AVFoundation 二维码扫描视图
struct QRScannerRepresentable: UIViewControllerRepresentable {
    var resetToken: Int = 0
    let onDetect: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(lastResetToken: resetToken)
    }

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onDetect = onDetect
        return vc
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {
        uiViewController.onDetect = onDetect
        if context.coordinator.lastResetToken != resetToken {
            context.coordinator.lastResetToken = resetToken
            uiViewController.resumeScanning()
        }
    }

    final class Coordinator {
        var lastResetToken: Int
        init(lastResetToken: Int) {
            self.lastResetToken = lastResetToken
        }
    }
}

final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onDetect: ((String) -> Void)?
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.sunbeam.qr.session")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var configured = false
    private var didEmit = false
    private var statusLabel: UILabel?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer

        checkPermissionAndStart()
    }

    private func showStatus(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let label = self.statusLabel ?? {
                let l = UILabel()
                l.textColor = .white
                l.font = .systemFont(ofSize: 15, weight: .medium)
                l.textAlignment = .center
                l.numberOfLines = 0
                l.translatesAutoresizingMaskIntoConstraints = false
                self.view.addSubview(l)
                NSLayoutConstraint.activate([
                    l.centerXAnchor.constraint(equalTo: self.view.centerXAnchor),
                    l.centerYAnchor.constraint(equalTo: self.view.centerYAnchor),
                    l.leadingAnchor.constraint(greaterThanOrEqualTo: self.view.leadingAnchor, constant: 32),
                    l.trailingAnchor.constraint(lessThanOrEqualTo: self.view.trailingAnchor, constant: -32),
                ])
                self.statusLabel = l
                return l
            }()
            label.text = text
        }
    }

    private func checkPermissionAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted {
                    self?.configureAndStart()
                } else {
                    self?.showStatus("请在系统设置中允许相机权限，\n或点右上角「手动输入」。")
                }
            }
        default:
            showStatus("相机权限未开启，\n请在系统设置中允许或点右上角「手动输入」。")
        }
    }

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.configured {
                guard let device = AVCaptureDevice.default(for: .video) else {
                    self.showStatus("当前设备无可用相机，请点右上角「手动输入」。")
                    return
                }
                guard let input = try? AVCaptureDeviceInput(device: device) else {
                    self.showStatus("无法初始化相机输入，请重试。")
                    return
                }
                self.session.beginConfiguration()
                if self.session.canAddInput(input) {
                    self.session.addInput(input)
                }
                let output = AVCaptureMetadataOutput()
                if self.session.canAddOutput(output) {
                    self.session.addOutput(output)
                    output.setMetadataObjectsDelegate(self, queue: .main)
                    if output.availableMetadataObjectTypes.contains(.qr) {
                        output.metadataObjectTypes = [.qr]
                    }
                }
                self.session.commitConfiguration()
                self.configured = true
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func resumeScanning() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async {
                self.didEmit = false
            }
            if self.configured && !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !didEmit,
              let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let val = obj.stringValue else { return }
        didEmit = true
        sessionQueue.async { [weak self] in
            if self?.session.isRunning == true {
                self?.session.stopRunning()
            }
            DispatchQueue.main.async {
                self?.onDetect?(val)
            }
        }
    }
}

// MARK: - 原生 ConPTY 终端 Sheet
struct TerminalSheet: View {
    @ObservedObject var model: SunbeamModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedId: UInt32?
    @State private var cmdText = ""

    var body: some View {
        let termBg = Color(red: 0.055, green: 0.063, blue: 0.071)
        let termBar = Color(red: 0.078, green: 0.086, blue: 0.098)

        return NavigationStack {
            VStack(spacing: 0) {
                // 标签栏（深色极简悬浮胶囊）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.ptySessions) { s in
                            let active = selectedId == s.id
                            HStack(spacing: 6) {
                                Text(s.title)
                                    .font(.caption.weight(.medium))
                                Button {
                                    model.closePty(s.id)
                                    if selectedId == s.id { selectedId = nil }
                                } label: {
                                    Image(systemName: "xmark").font(.system(size: 10))
                                        .foregroundStyle(active ? .black.opacity(0.65) : .white.opacity(0.55))
                                }
                            }
                            .foregroundStyle(active ? .black : .white.opacity(0.82))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                active ? Color.white : Color.white.opacity(0.08),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(active ? Color.clear : Color.white.opacity(0.12), lineWidth: 0.5)
                            )
                            .onTapGesture {
                                selectedId = s.id
                                model.subscribePty(s.id)
                            }
                        }
                        Button {
                            model.createPty()
                        } label: {
                            Image(systemName: "plus")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white.opacity(0.88))
                                .frame(width: 28, height: 28)
                                .background(Color.white.opacity(0.10), in: Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 0.5))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(termBar)

                // 终端输出区
                ScrollViewReader { proxy in
                    ScrollView {
                        let out = selectedId.flatMap { model.ptyBuffers[$0] } ?? "点击上方 + 新建 PowerShell 终端…"
                        Text(out)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .id("bottom")
                    }
                    .background(termBg)
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: selectedId.flatMap { model.ptyBuffers[$0]?.count } ?? 0) {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }

                // 快捷控制键 + 深色胶囊输入行
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ptyKey("Esc", "\u{1B}")
                        ptyKey("Tab", "\t")
                        ptyKey("Ctrl+C", "\u{03}")
                        ptyKey("↑", "\u{1B}[A")
                        ptyKey("↓", "\u{1B}[B")
                        ptyKey("Clear", "clear\r")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(termBar)

                HStack(spacing: 8) {
                    TextField("输入终端命令…", text: $cmdText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(.white)
                        .submitLabel(.send)
                        .onSubmit(sendCmd)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.6))

                    Button(action: sendCmd) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 36, height: 36)
                            .background(Color.white, in: Circle())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .background(termBar)
            }
            .navigationTitle("原生终端")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(termBar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if selectedId == nil, let first = model.ptySessions.first {
                selectedId = first.id
                model.subscribePty(first.id)
            }
        }
        .onChange(of: model.ptySessions.count) {
            if selectedId == nil, let first = model.ptySessions.first {
                selectedId = first.id
                model.subscribePty(first.id)
            }
        }
    }

    private func ptyKey(_ label: String, _ seq: String) -> some View {
        Button {
            if let id = selectedId { model.sendPtyInput(id, text: seq) }
        } label: {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.09), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.5))
        }
    }

    private func sendCmd() {
        guard let id = selectedId, !cmdText.isEmpty else { return }
        model.sendPtyInput(id, text: cmdText + "\r")
        cmdText = ""
    }
}

private struct PickedImageTransferable: Transferable {
    let image: UIImage

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { data in
            guard let img = UIImage(data: data) else {
                throw NSError(domain: "Sunbeam", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法解码图片"])
            }
            return PickedImageTransferable(image: img)
        }
    }
}

// MARK: - 选项 1：手机截图 / 图片上传到电脑对话框并发送（带预览 + 附带文字 + 自动回车开关）
struct ImageUploadSheet: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var entitlement: EntitlementManager
    let onRequirePremium: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var pickedItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var loadingImage = false
    @State private var caption = ""
    @State private var autoSend = true
    @State private var hintMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if !entitlement.canUse(.unlimitedImages) {
                    Section {
                        HStack(spacing: 10) {
                            let remaining = entitlement.remainingFreeImageUploads
                            VStack(alignment: .leading, spacing: 2) {
                                Text("本月免费上传额度")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(SunbeamTheme.ink)
                                Text("剩余 \(remaining) / \(EntitlementManager.freeMonthlyImageLimit) 张 · 每月 1 日自动重置")
                                    .font(.caption2)
                                    .foregroundStyle(remaining == 0 ? SunbeamTheme.danger : SunbeamTheme.secondary)
                            }
                            Spacer()
                            Button("升级不限") {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                onRequirePremium()
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(SunbeamTheme.graphite, in: Capsule())
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(SunbeamTheme.surface)
                }

                if let hint = hintMessage {
                    Text(hint)
                        .font(.footnote)
                        .foregroundStyle(SunbeamTheme.danger)
                }

                Section("选择截图或图片") {
                    PhotosPicker(selection: $pickedItem, matching: .images, photoLibrary: .shared()) {
                        HStack {
                            Label("从相册选择截图 / 图片", systemImage: "photo.on.rectangle")
                                .foregroundStyle(SunbeamTheme.ink)
                            Spacer()
                            if loadingImage {
                                ProgressView()
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(SunbeamTheme.ink.opacity(0.35))
                            }
                        }
                    }

                    Button {
                        readClipboardImage()
                    } label: {
                        HStack {
                            Label("读取剪贴板截图", systemImage: "doc.on.clipboard")
                                .foregroundStyle(SunbeamTheme.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(SunbeamTheme.ink.opacity(0.35))
                        }
                    }
                }

                if let img = selectedImage {
                    Section("预览") {
                        VStack(alignment: .leading, spacing: 10) {
                            ZStack(alignment: .topTrailing) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity, maxHeight: 220)
                                    .background(Color.black.opacity(0.04))
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                Button {
                                    selectedImage = nil
                                    pickedItem = nil
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 26, height: 26)
                                        .background(Color.black.opacity(0.55), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .padding(8)
                            }

                            Text("像素尺寸：\(Int(img.size.width * img.scale)) × \(Int(img.size.height * img.scale))（发送前自动烤正方向并压缩至 ≤1920px）")
                                .font(.caption2)
                                .foregroundStyle(SunbeamTheme.ink.opacity(0.55))
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("发送选项") {
                    TextField("附带文字说明（可选）…", text: $caption)
                        .submitLabel(.done)

                    Toggle("粘贴后自动回车发送", isOn: $autoSend)
                        .tint(SunbeamTheme.online)
                        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.8), trigger: autoSend)
                }

                Section {
                    Button {
                        uploadNow()
                    } label: {
                        HStack {
                            Spacer()
                            if model.isUploadingImage {
                                ProgressView().tint(.white)
                            } else {
                                Label(
                                    autoSend ? "上传并发送" : "上传并粘贴到对话框",
                                    systemImage: autoSend ? "paperplane.fill" : "doc.on.clipboard.fill"
                                )
                                .font(.headline)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(SunbeamButtonStyle(primary: true))
                    .disabled(selectedImage == nil || model.isUploadingImage || loadingImage)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }
            }
            .scrollContentBackground(.hidden)
            .background(SunbeamTheme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("上传截图到对话框")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(SunbeamTheme.ink)
                }
            }
        }
        .preferredColorScheme(.light)
        .onAppear {
            autoSend = model.submitEnter
        }
        .onChange(of: pickedItem) { _, newItem in
            guard let newItem else { return }
            hintMessage = nil
            loadingImage = true
            Task {
                var loaded: UIImage?
                if let wrapped = try? await newItem.loadTransferable(type: PickedImageTransferable.self) {
                    loaded = wrapped.image
                } else if let data = try? await newItem.loadTransferable(type: Data.self),
                          let img = UIImage(data: data) {
                    loaded = img
                }
                await MainActor.run {
                    loadingImage = false
                    pickedItem = nil
                    if let loaded {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        selectedImage = loaded
                    } else {
                        hintMessage = "无法读取所选图片（可能是 iCloud 未下载原图或格式不支持），请重试"
                    }
                }
            }
        }
    }

    private func readClipboardImage() {
        hintMessage = nil
        if let img = UIPasteboard.general.image {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            selectedImage = img
        } else {
            hintMessage = "剪贴板暂无图片（截屏后点击「拷贝」即可直接读取）"
        }
    }

    private func uploadNow() {
        guard entitlement.canUploadImage() else {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onRequirePremium()
            return
        }
        guard let img = selectedImage else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        entitlement.recordImageUpload()
        model.sendImagePaste(
            img,
            caption: trimmedCaption.isEmpty ? nil : trimmedCaption,
            submitEnter: autoSend
        )
        dismiss()
    }
}
