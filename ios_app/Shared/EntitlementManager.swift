import Foundation
import LocalAuthentication
import StoreKit

/// Sunbeam Premium 专属增量功能（基础局域网控制永久免费）
enum PremiumFeature: String, CaseIterable, Identifiable {
    case remoteWAN
    case ultraQuality
    case keepAwake
    case unlimitedImages
    case multiHost
    case privacyCurtain
    case clipboardSync
    case macroBoard
    case biometricLock

    var id: String { rawValue }
}

/// 订阅页整合展示条目（6 条高密度核心权益覆盖全部 9 项高级能力）
struct PremiumBenefitItem: Identifiable {
    let id: String
    let icon: String
    let title: String
    let subtitle: String

    static let all: [PremiumBenefitItem] = [
        PremiumBenefitItem(
            id: "remote-wan",
            icon: "globe",
            title: "跨网远程直连（Tailscale / 公网）",
            subtitle: "出门 5G 随时随地加密直连家中电脑，购买即附 4 步极简配置教程"
        ),
        PremiumBenefitItem(
            id: "ultra-awake",
            icon: "sparkles.tv",
            title: "2K 原画画质 & 防自动息屏",
            subtitle: "解锁 2560px · 30fps 原画清晰度，远程值守保持电脑常亮不休眠"
        ),
        PremiumBenefitItem(
            id: "multi-images",
            icon: "rectangle.stack.badge.plus",
            title: "多台电脑管理 & 无限传图",
            subtitle: "突破 1 台电脑与每月 20 张截图限制，自由切换多台主机并无限上传"
        ),
        PremiumBenefitItem(
            id: "curtain-lock",
            icon: "eye.slash.fill",
            title: "真·隐私幕布 & 远程锁屏",
            subtitle: "电脑屏幕盖上防窥黑幕，手机照常清晰操控，并支持一键远程锁屏"
        ),
        PremiumBenefitItem(
            id: "clipboard",
            icon: "doc.on.clipboard.fill",
            title: "双向剪贴板同步",
            subtitle: "一键在手机与 Windows 电脑之间双向拉取或推送文本剪贴板"
        ),
        PremiumBenefitItem(
            id: "macro-faceid",
            icon: "bolt.fill",
            title: "AI 快捷宏 & Face ID 应用锁",
            subtitle: "一键发送常用 Prompt 与组合键宏，切回应用自动验证 Face ID 保护"
        ),
    ]
}

/// StoreKit 2 自动续费订阅档位定义
enum SunbeamSubscriptionPlan: String, CaseIterable, Identifiable {
    case monthly = "com.sunbeam.app.premium.monthly"
    case quarterly = "com.sunbeam.app.premium.quarterly"
    case yearly = "com.sunbeam.app.premium.yearly"

    var id: String { rawValue }

    static let allProductIDs: [String] = allCases.map(\.rawValue)

    var displayTitle: String {
        switch self {
        case .monthly: return "月度订阅"
        case .quarterly: return "季度订阅"
        case .yearly: return "年度订阅"
        }
    }

    var isRecommended: Bool {
        self == .yearly
    }

    var sortOrder: Int {
        switch self {
        case .monthly: return 0
        case .quarterly: return 1
        case .yearly: return 2
        }
    }
}

/// 统一订阅展示模型（正式 StoreKit 商品与自签预览模拟方案共用同一套卡片 UI）
struct SubscriptionOfferItem: Identifiable, Equatable {
    let id: String
    let title: String
    let displayPrice: String
    let periodLabel: String
    let trialBadge: String?
    let savingHint: String?
    let isRecommended: Bool
    let storeProduct: Product?

    static func == (lhs: SubscriptionOfferItem, rhs: SubscriptionOfferItem) -> Bool {
        lhs.id == rhs.id &&
            lhs.title == rhs.title &&
            lhs.displayPrice == rhs.displayPrice &&
            lhs.periodLabel == rhs.periodLabel &&
            lhs.trialBadge == rhs.trialBadge &&
            lhs.savingHint == rhs.savingHint &&
            lhs.isRecommended == rhs.isRecommended
    }
}

// 上架 App Store 前请核对 docs/APP_STORE_RELEASE_CHECKLIST.md
enum SunbeamLegal {
    static let termsURL = URL(string: "https://sunbeam.app/terms")!
    static let privacyURL = URL(string: "https://sunbeam.app/privacy")!
}

/// 快捷宏数据模型（支持文本/Prompt 模板与组合键快捷键）
struct MacroItem: Identifiable, Codable, Equatable {
    enum Kind: String, Codable {
        case text
        case hotkey
    }

    let id: String
    var title: String
    var kind: Kind
    var text: String?
    var submitEnter: Bool
    var vk: Int?
    var modifiers: [String]

    static let defaults: [MacroItem] = [
        MacroItem(
            id: "preset-cmd-palette",
            title: "命令面板 (Ctrl+Shift+P)",
            kind: .hotkey,
            text: nil,
            submitEnter: false,
            vk: 0x50,
            modifiers: ["ctrl", "shift"]
        ),
        MacroItem(
            id: "preset-alt-tab",
            title: "切换窗口 (Alt+Tab)",
            kind: .hotkey,
            text: nil,
            submitEnter: false,
            vk: 0x09,
            modifiers: ["alt"]
        ),
        MacroItem(
            id: "preset-ctrl-c",
            title: "中断任务 (Ctrl+C)",
            kind: .hotkey,
            text: nil,
            submitEnter: false,
            vk: 0x43,
            modifiers: ["ctrl"]
        ),
        MacroItem(
            id: "preset-win-d",
            title: "显示桌面 (Win+D)",
            kind: .hotkey,
            text: nil,
            submitEnter: false,
            vk: 0x44,
            modifiers: ["win"]
        ),
        MacroItem(
            id: "preset-explain-error",
            title: "解释报错并给出修复方案",
            kind: .text,
            text: "请解释这段报错的根本原因，并给出最小改动修复方案。",
            submitEnter: true,
            vk: nil,
            modifiers: []
        ),
        MacroItem(
            id: "preset-compact",
            title: "压缩对话 (/compact)",
            kind: .text,
            text: "/compact",
            submitEnter: true,
            vk: nil,
            modifiers: []
        ),
    ]
}

private enum StoreVerificationError: Error {
    case failedVerification
}

/// 统一权限管理器：正式包完全基于 Apple 原生 StoreKit 2 自动续费订阅；
/// 仅在 CI 显式传入 SUNBEAM_PREVIEW_STORE 宏的无签预览包中启用本地模拟订阅预览。
@MainActor
final class EntitlementManager: ObservableObject {
    @Published private(set) var isPremium: Bool = false
    @Published private(set) var products: [Product] = []
    @Published private(set) var activeProductID: String?
    @Published private(set) var subscriptionStatusText: String?
    @Published private(set) var expirationDate: Date?
    @Published private(set) var willAutoRenew: Bool = false
    @Published private(set) var isLoadingProducts: Bool = false
    @Published private(set) var isPurchasing: Bool = false
    @Published var statusMessage: String?
    @Published var statusIsError: Bool = false

    @Published var biometricLockEnabled: Bool = false
    @Published var isAppLocked: Bool = false
    @Published var macros: [MacroItem] = []
    @Published private(set) var monthlyImageUploadCount: Int = 0

    static let freeMonthlyImageLimit = 20

    private let legacyLicenseLabelKey = "sunbeam.v2.entitlement.label"
    private let biometricKey = "sunbeam.v2.biometric_lock"
    private let macrosKey = "sunbeam.v2.macros"
    private let imageQuotaKey = "sunbeam.v2.image_quota"
    #if SUNBEAM_PREVIEW_STORE
    private let previewProductIDKey = "sunbeam.preview.active_product_id"
    #endif

    nonisolated(unsafe) private var updatesTask: Task<Void, Never>?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter
    }()

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    init() {
        loadLocalPreferences()
        #if SUNBEAM_PREVIEW_STORE
        if let previewID = UserDefaults.standard.string(forKey: previewProductIDKey),
           SunbeamSubscriptionPlan.allProductIDs.contains(previewID) {
            applyPreviewSubscription(productID: previewID)
        }
        #endif
        updatesTask = listenForTransactions()
        Task { [weak self] in
            await self?.initializeStore()
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    private func loadLocalPreferences() {
        // 清理旧版本遗留的离线授权文案缓存
        UserDefaults.standard.removeObject(forKey: legacyLicenseLabelKey)

        biometricLockEnabled = UserDefaults.standard.bool(forKey: biometricKey)

        if let data = UserDefaults.standard.data(forKey: macrosKey),
           let decoded = try? JSONDecoder().decode([MacroItem].self, from: data),
           !decoded.isEmpty {
            macros = decoded
        } else {
            macros = MacroItem.defaults
        }

        loadMonthlyImageQuota()
    }

    private func currentMonthKey() -> String {
        Self.monthFormatter.string(from: Date())
    }

    private func loadMonthlyImageQuota() {
        let currentMonth = currentMonthKey()
        if let raw = SunbeamKeychain.read(imageQuotaKey),
           let str = String(data: raw, encoding: .utf8) {
            let parts = str.split(separator: ":")
            if parts.count == 2, String(parts[0]) == currentMonth, let count = Int(parts[1]) {
                monthlyImageUploadCount = max(0, count)
                return
            }
        }
        monthlyImageUploadCount = 0
    }

    var remainingFreeImageUploads: Int {
        loadMonthlyImageQuotaIfNeeded()
        return max(0, Self.freeMonthlyImageLimit - monthlyImageUploadCount)
    }

    private func loadMonthlyImageQuotaIfNeeded() {
        let currentMonth = currentMonthKey()
        if let raw = SunbeamKeychain.read(imageQuotaKey),
           let str = String(data: raw, encoding: .utf8),
           let first = str.split(separator: ":").first,
           String(first) != currentMonth {
            monthlyImageUploadCount = 0
        }
    }

    func canUploadImage() -> Bool {
        isPremium || remainingFreeImageUploads > 0
    }

    func recordImageUpload() {
        guard !isPremium else { return }
        loadMonthlyImageQuota()
        monthlyImageUploadCount += 1
        let payload = "\(currentMonthKey()):\(monthlyImageUploadCount)"
        if let data = payload.data(using: .utf8) {
            SunbeamKeychain.write(imageQuotaKey, data: data)
        }
    }

    func canBindHost(hostId: String, existingHostIds: [String]) -> Bool {
        isPremium || existingHostIds.isEmpty || existingHostIds.contains(hostId)
    }

    private func initializeStore() async {
        await loadProducts()
        await refreshEntitlements()
    }

    func canUse(_ feature: PremiumFeature) -> Bool {
        _ = feature
        return isPremium
    }

    /// 是否正在使用编译期隔离的自签预览模拟商店（正式包恒为 false）
    var isUsingPreviewStore: Bool {
        #if SUNBEAM_PREVIEW_STORE
        return products.isEmpty
        #else
        return false
        #endif
    }

    /// 供订阅页统一渲染的方案列表
    var displayOffers: [SubscriptionOfferItem] {
        if !products.isEmpty {
            return products.map { product in
                let plan = SunbeamSubscriptionPlan(rawValue: product.id)
                return SubscriptionOfferItem(
                    id: product.id,
                    title: plan?.displayTitle ?? product.displayName,
                    displayPrice: product.displayPrice,
                    periodLabel: periodLabel(for: product),
                    trialBadge: introductoryOfferBadge(for: product),
                    savingHint: computeSavingHint(for: plan),
                    isRecommended: plan?.isRecommended ?? false,
                    storeProduct: product
                )
            }
        }
        #if SUNBEAM_PREVIEW_STORE
        return [
            SubscriptionOfferItem(
                id: SunbeamSubscriptionPlan.monthly.rawValue,
                title: "月度订阅",
                displayPrice: "¥19.00",
                periodLabel: "/ 月",
                trialBadge: "首 7 天免费试用",
                savingHint: nil,
                isRecommended: false,
                storeProduct: nil
            ),
            SubscriptionOfferItem(
                id: SunbeamSubscriptionPlan.quarterly.rawValue,
                title: "季度订阅",
                displayPrice: "¥49.00",
                periodLabel: "/ 季",
                trialBadge: nil,
                savingHint: "相比月付立省约 14%",
                isRecommended: false,
                storeProduct: nil
            ),
            SubscriptionOfferItem(
                id: SunbeamSubscriptionPlan.yearly.rawValue,
                title: "年度订阅",
                displayPrice: "¥99.00",
                periodLabel: "/ 年",
                trialBadge: nil,
                savingHint: "相比月付立省约 57%",
                isRecommended: true,
                storeProduct: nil
            ),
        ]
        #else
        return []
        #endif
    }

    // MARK: - StoreKit 2 商品与订阅权益

    func loadProducts() async {
        guard !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }

        do {
            let loaded = try await Product.products(for: SunbeamSubscriptionPlan.allProductIDs)
            products = loaded.sorted { lhs, rhs in
                let lo = SunbeamSubscriptionPlan(rawValue: lhs.id)?.sortOrder ?? 99
                let ro = SunbeamSubscriptionPlan(rawValue: rhs.id)?.sortOrder ?? 99
                if lo != ro { return lo < ro }
                return lhs.price < rhs.price
            }
            if statusIsError {
                statusMessage = nil
                statusIsError = false
            }
        } catch {
            if !isUsingPreviewStore {
                statusMessage = "无法加载订阅方案：\(error.localizedDescription)"
                statusIsError = true
            }
        }
    }

    func refreshEntitlements() async {
        var bestTransaction: Transaction?
        let now = Date()

        for await result in Transaction.currentEntitlements {
            guard let transaction = try? checkVerified(result) else { continue }
            guard SunbeamSubscriptionPlan.allProductIDs.contains(transaction.productID) else { continue }
            guard transaction.revocationDate == nil else { continue }
            if let expiry = transaction.expirationDate, expiry <= now {
                continue
            }

            if let current = bestTransaction {
                let currentExp = current.expirationDate ?? .distantFuture
                let nextExp = transaction.expirationDate ?? .distantFuture
                if nextExp > currentExp {
                    bestTransaction = transaction
                }
            } else {
                bestTransaction = transaction
            }
        }

        if let tx = bestTransaction {
            var autoRenew = false
            if let product = products.first(where: { $0.id == tx.productID }),
               let statuses = try? await product.subscription?.status {
                for state in statuses {
                    guard case .verified(let renewal) = state.renewalInfo else { continue }
                    if renewal.currentProductID == tx.productID || state.state == .subscribed || state.state == .inGracePeriod {
                        autoRenew = renewal.willAutoRenew
                        break
                    }
                }
            }

            let planName = SunbeamSubscriptionPlan(rawValue: tx.productID)?.displayTitle ?? "Premium 订阅"
            let statusText: String
            if let expiry = tx.expirationDate {
                let dateStr = Self.dateFormatter.string(from: expiry)
                statusText = autoRenew
                    ? "\(planName) · 自动续费于 \(dateStr)"
                    : "\(planName) · 有效期至 \(dateStr)"
            } else {
                statusText = "\(planName) · 已生效"
            }

            isPremium = true
            activeProductID = tx.productID
            expirationDate = tx.expirationDate
            willAutoRenew = autoRenew
            subscriptionStatusText = statusText
        } else {
            #if SUNBEAM_PREVIEW_STORE
            if let previewID = UserDefaults.standard.string(forKey: previewProductIDKey),
               SunbeamSubscriptionPlan.allProductIDs.contains(previewID) {
                applyPreviewSubscription(productID: previewID)
                return
            }
            #endif

            isPremium = false
            activeProductID = nil
            expirationDate = nil
            willAutoRenew = false
            subscriptionStatusText = nil

            // 订阅过期或撤销时自动关闭 Face ID 应用锁，防止用户被锁在应用外
            if biometricLockEnabled || isAppLocked {
                biometricLockEnabled = false
                isAppLocked = false
                UserDefaults.standard.set(false, forKey: biometricKey)
            }
        }
    }

    func purchaseOffer(_ offer: SubscriptionOfferItem) async -> Bool {
        if let product = offer.storeProduct {
            return await purchase(product)
        }
        #if SUNBEAM_PREVIEW_STORE
        guard !isPurchasing else { return false }
        isPurchasing = true
        statusMessage = nil
        statusIsError = false
        defer { isPurchasing = false }

        try? await Task.sleep(nanoseconds: 350_000_000)
        UserDefaults.standard.set(offer.id, forKey: previewProductIDKey)
        applyPreviewSubscription(productID: offer.id)
        statusMessage = "已开启 Sunbeam Premium（自签预览模拟）"
        statusIsError = false
        return true
        #else
        return false
        #endif
    }

    func purchase(_ product: Product) async -> Bool {
        guard !isPurchasing else { return false }
        isPurchasing = true
        statusMessage = nil
        statusIsError = false
        defer { isPurchasing = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try checkVerified(verification)
                await transaction.finish()
                await refreshEntitlements()
                statusMessage = "已成功订阅 Sunbeam Premium"
                statusIsError = false
                return true
            case .userCancelled:
                return false
            case .pending:
                statusMessage = "购买正在等待批准，完成后将自动解锁 Premium"
                statusIsError = false
                return false
            @unknown default:
                statusMessage = "购买未完成，请稍后重试"
                statusIsError = true
                return false
            }
        } catch StoreVerificationError.failedVerification {
            statusMessage = "交易验证失败，请稍后尝试恢复购买"
            statusIsError = true
            return false
        } catch {
            statusMessage = "订阅失败：\(error.localizedDescription)"
            statusIsError = true
            return false
        }
    }

    func restorePurchases() async {
        guard !isPurchasing else { return }
        isPurchasing = true
        statusMessage = nil
        statusIsError = false
        defer { isPurchasing = false }

        #if SUNBEAM_PREVIEW_STORE
        if isUsingPreviewStore {
            await refreshEntitlements()
            statusMessage = isPremium ? "已恢复模拟订阅（自签预览）" : "当前暂无已开启的模拟订阅"
            statusIsError = false
            return
        }
        #endif

        do {
            try await AppStore.sync()
            await refreshEntitlements()
            if isPremium {
                statusMessage = "已恢复 Sunbeam Premium 订阅"
                statusIsError = false
            } else {
                statusMessage = "未找到可恢复的有效订阅"
                statusIsError = false
            }
        } catch {
            statusMessage = "恢复购买失败：\(error.localizedDescription)"
            statusIsError = true
        }
    }

    #if SUNBEAM_PREVIEW_STORE
    func resetPreviewSubscription() {
        UserDefaults.standard.removeObject(forKey: previewProductIDKey)
        isPremium = false
        activeProductID = nil
        expirationDate = nil
        willAutoRenew = false
        subscriptionStatusText = nil
        if biometricLockEnabled || isAppLocked {
            biometricLockEnabled = false
            isAppLocked = false
            UserDefaults.standard.set(false, forKey: biometricKey)
        }
        statusMessage = "已重置为未订阅状态（自签预览）"
        statusIsError = false
    }

    private func applyPreviewSubscription(productID: String) {
        let plan = SunbeamSubscriptionPlan(rawValue: productID) ?? .yearly
        let cal = Calendar.current
        let expiry: Date
        switch plan {
        case .monthly:
            expiry = cal.date(byAdding: .month, value: 1, to: Date()) ?? Date()
        case .quarterly:
            expiry = cal.date(byAdding: .month, value: 3, to: Date()) ?? Date()
        case .yearly:
            expiry = cal.date(byAdding: .year, value: 1, to: Date()) ?? Date()
        }
        let dateStr = Self.dateFormatter.string(from: expiry)

        isPremium = true
        activeProductID = plan.rawValue
        expirationDate = expiry
        willAutoRenew = true
        subscriptionStatusText = "\(plan.displayTitle) · 自动续费于 \(dateStr)（预览）"
    }
    #endif

    func introductoryOfferBadge(for product: Product) -> String? {
        guard let offer = product.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else {
            return nil
        }
        let value = offer.period.value
        switch offer.period.unit {
        case .day: return "首 \(value) 天免费试用"
        case .week: return "首 \(value * 7) 天免费试用"
        case .month: return "首 \(value) 个月免费试用"
        case .year: return "首 \(value) 年免费试用"
        @unknown default: return "含免费试用"
        }
    }

    func periodLabel(for product: Product) -> String {
        guard let period = product.subscription?.subscriptionPeriod else {
            return ""
        }
        switch period.unit {
        case .day: return period.value == 1 ? "/ 天" : "/ \(period.value) 天"
        case .week: return period.value == 1 ? "/ 周" : "/ \(period.value) 周"
        case .month:
            if period.value == 3 { return "/ 季" }
            return period.value == 1 ? "/ 月" : "/ \(period.value) 个月"
        case .year: return period.value == 1 ? "/ 年" : "/ \(period.value) 年"
        @unknown default: return ""
        }
    }

    private func computeSavingHint(for plan: SunbeamSubscriptionPlan?) -> String? {
        guard let plan, plan != .monthly,
              let monthly = products.first(where: { $0.id == SunbeamSubscriptionPlan.monthly.rawValue }),
              let target = products.first(where: { $0.id == plan.rawValue }) else {
            return nil
        }
        let months: Decimal = (plan == .quarterly) ? 3 : 12
        let baseline = NSDecimalNumber(decimal: monthly.price * months).doubleValue
        let actual = NSDecimalNumber(decimal: target.price).doubleValue
        guard baseline > 0, actual < baseline else { return nil }
        let percent = Int(round((1.0 - actual / baseline) * 100.0))
        return percent > 0 ? "相比月付立省约 \(percent)%" : nil
    }

    private func listenForTransactions() -> Task<Void, Never> {
        Task.detached(priority: .background) { [weak self] in
            for await result in Transaction.updates {
                guard let self else { break }
                if case .verified(let transaction) = result {
                    await transaction.finish()
                    await self.refreshEntitlements()
                }
            }
        }
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let safe):
            return safe
        case .unverified:
            throw StoreVerificationError.failedVerification
        }
    }

    // MARK: - Face ID 应用锁

    func setBiometricLock(_ enabled: Bool) {
        biometricLockEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: biometricKey)
        if !enabled {
            isAppLocked = false
        }
    }

    func lockIfNeeded() {
        if isPremium && biometricLockEnabled {
            isAppLocked = true
        }
    }

    func authenticateBiometric() async {
        guard isAppLocked else { return }
        let context = LAContext()
        context.localizedCancelTitle = "稍后"
        var err: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            isAppLocked = false
            return
        }
        let ok = await withCheckedContinuation { continuation in
            context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "验证身份以解锁 Sunbeam 远程桌面"
            ) { success, _ in
                continuation.resume(returning: success)
            }
        }
        if ok {
            isAppLocked = false
        }
    }

    // MARK: - 快捷宏持久化

    func addMacro(_ item: MacroItem) {
        macros.append(item)
        saveMacros()
    }

    func deleteMacro(id: String) {
        macros.removeAll { $0.id == id }
        saveMacros()
    }

    private func saveMacros() {
        if let data = try? JSONEncoder().encode(macros) {
            UserDefaults.standard.set(data, forKey: macrosKey)
        }
    }
}
