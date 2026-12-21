import StoreKit
import SwiftUI

// MARK: - Premium 极简徽章
struct ProBadge: View {
    var body: some View {
        Text("PRO")
            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
            .tracking(0.3)
            .foregroundStyle(.white)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2)
            .background(SunbeamTheme.graphite, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
    }
}

// MARK: - Sunbeam Premium 订阅弹窗（StoreKit 2）
struct SubscriptionSheet: View {
    @ObservedObject var entitlement: EntitlementManager
    var onPurchaseSuccess: (() -> Void)? = nil
    var onOpenRemoteGuide: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var selectedOfferID: String = SunbeamSubscriptionPlan.yearly.rawValue
    @State private var showManageSubscriptions = false
    #if SUNBEAM_PREVIEW_STORE
    @State private var selectedOtherChannel: OtherPaymentChannel?
    #endif

    private var selectedOffer: SubscriptionOfferItem? {
        if let matched = entitlement.displayOffers.first(where: { $0.id == selectedOfferID }) {
            return matched
        }
        return entitlement.displayOffers.first(where: { $0.id == SunbeamSubscriptionPlan.yearly.rawValue })
            ?? entitlement.displayOffers.first
    }

    var body: some View {
        NavigationStack {
            List {
                // 顶部品牌简介卡
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            SunbeamBrandMark(size: 40)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("Sunbeam Premium")
                                        .font(.title3.weight(.semibold))
                                        .foregroundStyle(SunbeamTheme.ink)
                                    if entitlement.isPremium {
                                        Image(systemName: "checkmark.seal.fill")
                                            .font(.subheadline)
                                            .foregroundStyle(SunbeamTheme.online)
                                    }
                                }
                                Text(
                                    entitlement.isPremium
                                        ? (entitlement.subscriptionStatusText ?? "有效订阅中")
                                        : "基础局域网免费，订阅解锁跨网、原画等进阶能力"
                                )
                                .font(.caption)
                                .foregroundStyle(SunbeamTheme.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(SunbeamTheme.surface)

                // 专属进阶功能清单（6 条整合展示项覆盖全部 9 项高级能力）
                Section("专属进阶能力") {
                    ForEach(PremiumBenefitItem.all) { feature in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: feature.icon)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 32)
                                .background(
                                    SunbeamTheme.graphite,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                            VStack(alignment: .leading, spacing: 2.5) {
                                Text(feature.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(SunbeamTheme.ink)
                                Text(feature.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(SunbeamTheme.secondary)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
                .listRowBackground(SunbeamTheme.surface)

                // 订阅方案 / 管理状态
                if entitlement.isPremium {
                    Section("当前订阅") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entitlement.subscriptionStatusText ?? "Sunbeam Premium 已生效")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(SunbeamTheme.ink)
                            if entitlement.expirationDate != nil {
                                Text(entitlement.willAutoRenew ? "将在到期前自动续费，可在系统设置中随时取消。" : "自动续费已关闭，到期前仍可完整使用全部权益。")
                                    .font(.caption)
                                    .foregroundStyle(SunbeamTheme.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(SunbeamTheme.surface)

                    Section {
                        #if SUNBEAM_PREVIEW_STORE
                        if entitlement.isUsingPreviewStore {
                            Button {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                entitlement.resetPreviewSubscription()
                            } label: {
                                HStack {
                                    Spacer()
                                    Text("重置模拟订阅（切回未订阅预览）")
                                        .font(.headline)
                                    Spacer()
                                }
                            }
                            .buttonStyle(SunbeamButtonStyle(primary: false))
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 4, trailing: 0))
                        } else {
                            manageSubscriptionButton
                        }
                        #else
                        manageSubscriptionButton
                        #endif

                        if let onOpenRemoteGuide {
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                onOpenRemoteGuide()
                            } label: {
                                HStack {
                                    Spacer()
                                    Label("查看跨网连接配置教程", systemImage: "book.closed")
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                }
                            }
                            .buttonStyle(SunbeamButtonStyle(primary: false, compact: true))
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 4, trailing: 0))
                        }

                        Button {
                            Task { await entitlement.restorePurchases() }
                        } label: {
                            HStack {
                                Spacer()
                                Text("恢复购买")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(SunbeamTheme.secondary)
                                Spacer()
                            }
                        }
                        .disabled(entitlement.isPurchasing)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 6, trailing: 0))
                    } footer: {
                        #if SUNBEAM_PREVIEW_STORE
                        if entitlement.isUsingPreviewStore {
                            Text("当前为无签自签预览包，点击上方按钮可随时切换回未订阅界面重新体验购买流程。")
                                .font(.caption2)
                                .foregroundStyle(SunbeamTheme.secondary)
                        }
                        #endif
                    }
                } else {
                    Section("选择订阅方案") {
                        if entitlement.isLoadingProducts && entitlement.displayOffers.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("正在加载订阅方案…")
                                    .font(.subheadline)
                                    .foregroundStyle(SunbeamTheme.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 14)
                            .listRowBackground(SunbeamTheme.surface)
                        } else if entitlement.displayOffers.isEmpty {
                            VStack(spacing: 10) {
                                Text("暂未获取到可用订阅方案")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(SunbeamTheme.ink)
                                Text("请确认网络连接正常，或在 Xcode 中启用 Sunbeam.storekit 本地配置进行测试。")
                                    .font(.caption)
                                    .foregroundStyle(SunbeamTheme.secondary)
                                    .multilineTextAlignment(.center)
                                Button("重新加载方案") {
                                    Task { await entitlement.loadProducts() }
                                }
                                .buttonStyle(SunbeamButtonStyle(primary: false, compact: true))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .listRowBackground(SunbeamTheme.surface)
                        } else {
                            VStack(spacing: 8) {
                                ForEach(entitlement.displayOffers, id: \.id) { offer in
                                    planCard(for: offer)
                                }
                            }
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        }
                    }

                    #if SUNBEAM_PREVIEW_STORE
                    if entitlement.isUsingPreviewStore && !entitlement.displayOffers.isEmpty {
                        Section("其他购买渠道") {
                            ForEach(OtherPaymentChannel.allCases) { channel in
                                Button {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    selectedOtherChannel = channel
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: channel.icon)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(SunbeamTheme.ink)
                                            .frame(width: 30, height: 30)
                                            .background(SunbeamTheme.subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        VStack(alignment: .leading, spacing: 1.5) {
                                            Text(channel.title)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(SunbeamTheme.ink)
                                            Text(channel.subtitle)
                                                .font(.caption2)
                                                .foregroundStyle(SunbeamTheme.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(SunbeamTheme.secondary.opacity(0.6))
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                        .listRowBackground(SunbeamTheme.surface)
                    }
                    #endif

                    if let msg = entitlement.statusMessage {
                        Section {
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(entitlement.statusIsError ? SunbeamTheme.danger : SunbeamTheme.online)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                    }

                    Section {
                        Button {
                            guard let offer = selectedOffer else { return }
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            Task {
                                let success = await entitlement.purchaseOffer(offer)
                                if success {
                                    if let onPurchaseSuccess {
                                        onPurchaseSuccess()
                                    } else {
                                        dismiss()
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Spacer()
                                if entitlement.isPurchasing {
                                    ProgressView().tint(.white)
                                } else {
                                    Text(subscribeButtonTitle)
                                        .font(.headline)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(SunbeamButtonStyle(primary: true))
                        .disabled(selectedOffer == nil || entitlement.isPurchasing)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

                        Button {
                            Task { await entitlement.restorePurchases() }
                        } label: {
                            HStack {
                                Spacer()
                                Text("恢复购买")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(SunbeamTheme.secondary)
                                Spacer()
                            }
                        }
                        .disabled(entitlement.isPurchasing)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 4, trailing: 0))
                    } footer: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("确认购买后将通过你的 Apple ID 账户扣款。订阅将在当前周期结束前 24 小时内自动续费，除非你在当前周期结束至少 24 小时前取消。可随时前往「系统设置 → Apple 账户 → 订阅」管理或取消。")
                                .font(.caption2)
                                .foregroundStyle(SunbeamTheme.secondary)

                            HStack(spacing: 14) {
                                Link("使用条款", destination: SunbeamLegal.termsURL)
                                Text("·").foregroundStyle(SunbeamTheme.secondary.opacity(0.6))
                                Link("隐私政策", destination: SunbeamLegal.privacyURL)
                            }
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(SunbeamTheme.ink.opacity(0.75))

                            #if SUNBEAM_PREVIEW_STORE
                            if entitlement.isUsingPreviewStore {
                                Text("当前为自签预览包，订阅流程为本地模拟；上架 App Store 正式包将自动切换至 Apple StoreKit 2。")
                                    .font(.caption2)
                                    .foregroundStyle(SunbeamTheme.secondary)
                            }
                            #endif
                        }
                        .padding(.top, 4)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SunbeamTheme.canvas)
            .navigationTitle("Premium")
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
        .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
        #if SUNBEAM_PREVIEW_STORE
        .sheet(item: $selectedOtherChannel) { channel in
            if let offer = selectedOffer {
                OtherPaymentChannelSheet(
                    channel: channel,
                    offer: offer,
                    entitlement: entitlement,
                    onUnlocked: {
                        selectedOtherChannel = nil
                        if let onPurchaseSuccess {
                            onPurchaseSuccess()
                        } else {
                            dismiss()
                        }
                    }
                )
                .presentationDetents([.fraction(0.46), .medium])
                .presentationDragIndicator(.visible)
            }
        }
        #endif
        .task {
            if entitlement.products.isEmpty {
                await entitlement.loadProducts()
            }
            syncDefaultSelection()
        }
        .onChange(of: entitlement.displayOffers.map(\.id)) {
            syncDefaultSelection()
        }
    }

    private var manageSubscriptionButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showManageSubscriptions = true
        } label: {
            HStack {
                Spacer()
                Text("管理订阅")
                    .font(.headline)
                Spacer()
            }
        }
        .buttonStyle(SunbeamButtonStyle(primary: true))
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 4, trailing: 0))
    }

    private var subscribeButtonTitle: String {
        guard let offer = selectedOffer else { return "立即订阅" }
        if offer.trialBadge != nil {
            return "开始 7 天免费试用"
        }
        return "立即订阅 · \(offer.displayPrice)\(offer.periodLabel)"
    }

    private func syncDefaultSelection() {
        guard !entitlement.displayOffers.isEmpty else { return }
        if entitlement.displayOffers.contains(where: { $0.id == selectedOfferID }) {
            return
        }
        selectedOfferID = entitlement.displayOffers.first(where: { $0.id == SunbeamSubscriptionPlan.yearly.rawValue })?.id
            ?? entitlement.displayOffers[0].id
    }

    private func planCard(for offer: SubscriptionOfferItem) -> some View {
        let isSelected = selectedOffer?.id == offer.id

        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            selectedOfferID = offer.id
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(isSelected ? SunbeamTheme.ink : SunbeamTheme.secondary.opacity(0.45))

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(offer.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SunbeamTheme.ink)
                        if offer.isRecommended {
                            Text("推荐")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(SunbeamTheme.graphite, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }

                    if let trialBadge = offer.trialBadge {
                        Text(trialBadge)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(SunbeamTheme.online)
                    } else if let savingHint = offer.savingHint {
                        Text(savingHint)
                            .font(.caption2)
                            .foregroundStyle(SunbeamTheme.secondary)
                    } else {
                        Text("按周期自动续费，可随时取消")
                            .font(.caption2)
                            .foregroundStyle(SunbeamTheme.secondary)
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 1) {
                    Text(offer.displayPrice)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(SunbeamTheme.ink)
                    Text(offer.periodLabel)
                        .font(.caption2)
                        .foregroundStyle(SunbeamTheme.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? SunbeamTheme.ink : SunbeamTheme.hairline, lineWidth: isSelected ? 1.5 : 0.6)
            )
        }
        .buttonStyle(.plain)
    }
}

#if SUNBEAM_PREVIEW_STORE
private enum OtherPaymentChannel: String, CaseIterable, Identifiable {
    case wechat
    case alipay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wechat: return "微信支付"
        case .alipay: return "支付宝"
        }
    }

    var subtitle: String {
        switch self {
        case .wechat: return "自签/外部渠道预览 · 支持扫码或授权续费"
        case .alipay: return "自签/外部渠道预览 · 支持快捷支付"
        }
    }

    var icon: String {
        switch self {
        case .wechat: return "message.fill"
        case .alipay: return "creditcard.fill"
        }
    }
}

private struct OtherPaymentChannelSheet: View {
    let channel: OtherPaymentChannel
    let offer: SubscriptionOfferItem
    @ObservedObject var entitlement: EntitlementManager
    let onUnlocked: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                VStack(spacing: 8) {
                    Image(systemName: channel.icon)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(SunbeamTheme.graphite, in: RoundedRectangle(cornerRadius: 15, style: .continuous))

                    Text("通过\(channel.title)订阅")
                        .font(.headline)
                        .foregroundStyle(SunbeamTheme.ink)

                    Text("当前所选方案：\(offer.title)（\(offer.displayPrice)\(offer.periodLabel)）")
                        .font(.subheadline)
                        .foregroundStyle(SunbeamTheme.secondary)
                }
                .padding(.top, 8)

                Text("当前为无签自签预览包，可在下方直接模拟完成\(channel.title)并解锁全部 Premium 权益。正式上架 App Store 的版本会自动隐藏外部支付渠道，仅保留 Apple StoreKit 2 订阅（中国区 Apple ID 本身也可绑定微信/支付宝扣款）。")
                    .font(.caption)
                    .foregroundStyle(SunbeamTheme.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                    )

                Spacer(minLength: 4)

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    Task {
                        let ok = await entitlement.purchaseOffer(offer)
                        if ok { onUnlocked() }
                    }
                } label: {
                    HStack {
                        Spacer()
                        if entitlement.isPurchasing {
                            ProgressView().tint(.white)
                        } else {
                            Text("模拟完成\(channel.title)并解锁")
                                .font(.headline)
                        }
                        Spacer()
                    }
                }
                .buttonStyle(SunbeamButtonStyle(primary: true))
                .disabled(entitlement.isPurchasing)
            }
            .padding(20)
            .background(SunbeamTheme.canvas)
            .navigationTitle(channel.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(SunbeamTheme.ink)
                }
            }
        }
        .preferredColorScheme(.light)
    }
}
#endif

// MARK: - 购买后自动弹出：跨网连接 4 步极简使用教程
struct RemoteSetupGuideSheet: View {
    let hasPairedHost: Bool
    let onOpenNetworkSettings: () -> Void
    let onOpenPair: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var copiedFirewallCmd = false

    private static let firewallCommand =
        "New-NetFirewallRule -DisplayName \"Sunbeam Host 9420\" -Direction Inbound -Protocol TCP -LocalPort 9420 -Action Allow -Profile Private,Public"

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // 顶部欢迎卡片
                    HStack(spacing: 12) {
                        SunbeamBrandMark(size: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(SunbeamTheme.online)
                                Text("已开通 Sunbeam Premium")
                                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                                    .foregroundStyle(SunbeamTheme.ink)
                            }
                            Text("按以下 4 步完成配置，出门 5G 也能加密直连家中电脑。")
                                .font(.caption)
                                .foregroundStyle(SunbeamTheme.secondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                    )

                    guideStepCard(
                        number: "01",
                        title: "两端登录同一 Tailscale 账号",
                        detail: "在 Windows 电脑与 iPhone 上分别安装并登录同一个 Tailscale 账号，确保两端开关都处于开启状态（设备列表均显示绿点）。注意 iOS 同一时间只能开启一个 VPN，测试时请避免被其他代理顶掉。"
                    )

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 12) {
                            stepBadge("02")
                            VStack(alignment: .leading, spacing: 4) {
                                Text("放行电脑防火墙 9420 端口")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(SunbeamTheme.ink)
                                Text("以管理员身份打开 PowerShell，粘贴运行下方命令，确保 Private（专用）与 Public（公用）均放行 TCP 9420 入站。")
                                    .font(.caption)
                                    .foregroundStyle(SunbeamTheme.secondary)
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text(Self.firewallCommand)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(SunbeamTheme.ink)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Button {
                                UIPasteboard.general.string = Self.firewallCommand
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                copiedFirewallCmd = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                    copiedFirewallCmd = false
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: copiedFirewallCmd ? "checkmark" : "doc.on.doc")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text(copiedFirewallCmd ? "已复制命令" : "一键复制放行命令")
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                .foregroundStyle(copiedFirewallCmd ? SunbeamTheme.online : SunbeamTheme.ink)
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(copiedFirewallCmd ? SunbeamTheme.online.opacity(0.45) : SunbeamTheme.hairline, lineWidth: 0.6)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(11)
                        .background(SunbeamTheme.canvas, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(SunbeamTheme.hairline, lineWidth: 0.5)
                        )
                    }
                    .padding(14)
                    .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
                    )

                    guideStepCard(
                        number: "03",
                        title: "更新证书并填写 Tailscale IP",
                        detail: "启动新版 sunbeam-host.exe，它会自动生成包含 100.x.y.z 地址的合规 TLS 证书。重新扫码一次即可自动同步证书指纹与 Tailscale IP（也可在「设置 → 主机网络」中手动填写）。"
                    )

                    guideStepCard(
                        number: "04",
                        title: "切至 5G 流量验证跨网直连",
                        detail: "关闭手机 Wi-Fi 保持 Tailscale 开启，前往「设置 → 主机网络」点击「保存地址并重新测速」或「强制通过 Tailscale 直连」。顶部状态栏显示 Tailscale 与毫秒延迟即配置完成。"
                    )

                    VStack(spacing: 10) {
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            if hasPairedHost {
                                onOpenNetworkSettings()
                            } else {
                                onOpenPair()
                            }
                        } label: {
                            HStack {
                                Spacer()
                                Text(hasPairedHost ? "前往配置主机网络" : "立即扫码配对")
                                    .font(.headline)
                                Spacer()
                            }
                        }
                        .buttonStyle(SunbeamButtonStyle(primary: true))

                        Button {
                            dismiss()
                        } label: {
                            Text("稍后再看")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(SunbeamTheme.secondary)
                                .padding(.vertical, 6)
                        }
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 16)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            .background(SunbeamTheme.canvas)
            .navigationTitle("跨网使用教程")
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
    }

    private func guideStepCard(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            stepBadge(number)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SunbeamTheme.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(SunbeamTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SunbeamTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SunbeamTheme.hairline, lineWidth: 0.6)
        )
    }

    private func stepBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(SunbeamTheme.graphite, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - AI 编程快捷宏 & 指令板 MacroBoardSheet
struct MacroBoardSheet: View {
    @ObservedObject var model: SunbeamModel
    @ObservedObject var entitlement: EntitlementManager
    @Environment(\.dismiss) private var dismiss

    @State private var addingText = false
    @State private var newTitle = ""
    @State private var newPrompt = ""
    @State private var newSubmitEnter = true

    private var hotkeys: [MacroItem] { entitlement.macros.filter { $0.kind == .hotkey } }
    private var templates: [MacroItem] { entitlement.macros.filter { $0.kind == .text } }

    var body: some View {
        NavigationStack {
            List {
                Section("快捷组合键") {
                    if hotkeys.isEmpty {
                        Text("暂无组合键宏").foregroundStyle(SunbeamTheme.secondary)
                    } else {
                        ForEach(hotkeys) { item in
                            Button {
                                fire(item)
                            } label: {
                                HStack {
                                    Image(systemName: "command")
                                        .foregroundStyle(SunbeamTheme.ink.opacity(0.75))
                                        .frame(width: 24)
                                    Text(item.title)
                                        .foregroundStyle(SunbeamTheme.ink)
                                    Spacer()
                                    Image(systemName: "bolt.fill")
                                        .font(.caption)
                                        .foregroundStyle(SunbeamTheme.secondary.opacity(0.7))
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    entitlement.deleteMacro(id: item.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .listRowBackground(SunbeamTheme.surface)

                Section("AI 编程 Prompt 模板") {
                    if templates.isEmpty {
                        Text("暂无文本模板，点击下方新建").foregroundStyle(SunbeamTheme.secondary)
                    } else {
                        ForEach(templates) { item in
                            Button {
                                fire(item)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(SunbeamTheme.ink)
                                    if let t = item.text {
                                        Text(t)
                                            .font(.caption)
                                            .foregroundStyle(SunbeamTheme.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    entitlement.deleteMacro(id: item.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .listRowBackground(SunbeamTheme.surface)

                if addingText {
                    Section("新建 Prompt 模板") {
                        TextField("宏标题（如：写单元测试）", text: $newTitle)
                        TextField("要发送给电脑的内容…", text: $newPrompt)
                        Toggle("发送后自动回车", isOn: $newSubmitEnter)
                            .tint(SunbeamTheme.online)
                            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.8), trigger: newSubmitEnter)
                        HStack(spacing: 10) {
                            Button("保存") {
                                let t = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                let p = newPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !t.isEmpty, !p.isEmpty else { return }
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                entitlement.addMacro(
                                    MacroItem(
                                        id: UUID().uuidString,
                                        title: t,
                                        kind: .text,
                                        text: p,
                                        submitEnter: newSubmitEnter,
                                        vk: nil,
                                        modifiers: []
                                    )
                                )
                                newTitle = ""
                                newPrompt = ""
                                addingText = false
                            }
                            .buttonStyle(SunbeamButtonStyle(primary: true, compact: true))

                            Button("取消") {
                                addingText = false
                            }
                            .buttonStyle(SunbeamButtonStyle(primary: false, compact: true))
                        }
                    }
                    .listRowBackground(SunbeamTheme.surface)
                } else {
                    Section {
                        Button {
                            withAnimation { addingText = true }
                        } label: {
                            Label("新建 Prompt 指令模板", systemImage: "plus.circle.fill")
                                .foregroundStyle(SunbeamTheme.ink)
                        }
                    }
                    .listRowBackground(SunbeamTheme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(SunbeamTheme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("快捷宏")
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
    }

    private func fire(_ item: MacroItem) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        switch item.kind {
        case .hotkey:
            if let vk = item.vk {
                model.sendKey(vk: vk, modifiers: item.modifiers)
                model.showNotice("已触发：\(item.title)", duration: 2.0)
            }
        case .text:
            if let text = item.text, !text.isEmpty {
                model.recordHistory(text, kind: .sent)
                model.sendText(text, submitEnter: item.submitEnter)
                model.showNotice("已发送模板：\(item.title)", duration: 2.0)
            }
        }
        dismiss()
    }
}

// MARK: - Face ID 隐私应用锁遮罩
struct BiometricLockOverlay: View {
    @ObservedObject var entitlement: EntitlementManager

    var body: some View {
        ZStack {
            SunbeamTheme.canvas.ignoresSafeArea()
            VStack(spacing: 18) {
                SunbeamBrandMark(size: 56)
                Text("Sunbeam 已锁定")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(SunbeamTheme.ink)
                Text("验证 Face ID 或系统密码以继续操控电脑")
                    .font(.footnote)
                    .foregroundStyle(SunbeamTheme.secondary)
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await entitlement.authenticateBiometric() }
                } label: {
                    Label("解锁 Sunbeam", systemImage: "faceid")
                        .font(.headline)
                        .padding(.horizontal, 12)
                }
                .buttonStyle(SunbeamButtonStyle(primary: true))
                .padding(.horizontal, 48)
                .padding(.top, 8)
            }
        }
        .task {
            await entitlement.authenticateBiometric()
        }
    }
}
