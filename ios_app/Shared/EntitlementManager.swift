import CryptoKit
import Foundation
import LocalAuthentication

/// Sunbeam Premium 专属增量功能（普通版当前全部功能永久免费保留）
enum PremiumFeature: String, CaseIterable, Identifiable {
    case privacyCurtain
    case clipboardSync
    case macroBoard
    case biometricLock

    var id: String { rawValue }

    var title: String {
        switch self {
        case .privacyCurtain: return "真·隐私幕布 & 远程锁屏"
        case .clipboardSync: return "双向剪贴板同步"
        case .macroBoard: return "AI 编程快捷宏 & 指令板"
        case .biometricLock: return "Face ID 隐私应用锁"
        }
    }

    var subtitle: String {
        switch self {
        case .privacyCurtain: return "电脑屏幕盖上防窥黑幕，手机照常清晰操控，并支持一键远程锁屏"
        case .clipboardSync: return "一键在手机与 Windows 电脑之间双向拉取或推送文本剪贴板"
        case .macroBoard: return "一键发送常用 AI Prompt 模板与 Ctrl+Shift+P 等组合键宏"
        case .biometricLock: return "切回 Sunbeam 时自动通过 Face ID / 系统密码保护远程画面"
        }
    }

    var icon: String {
        switch self {
        case .privacyCurtain: return "eye.slash.fill"
        case .clipboardSync: return "doc.on.clipboard.fill"
        case .macroBoard: return "bolt.fill"
        case .biometricLock: return "faceid"
        }
    }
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

enum LicenseActivationResult {
    case success(String)
    case failure(String)
}

/// 统一权限管理器：普通版全部基础功能免费；Premium 支持离线 Ed25519 激活码 & 本地体验切换（后续可无缝接 StoreKit 2）
@MainActor
final class EntitlementManager: ObservableObject {
    @Published var isPremium: Bool = false
    @Published var licenseLabel: String?
    @Published var biometricLockEnabled: Bool = false
    @Published var isAppLocked: Bool = false
    @Published var macros: [MacroItem] = []

    private let premiumKey = "sunbeam.v2.entitlement.premium"
    private let licenseLabelKey = "sunbeam.v2.entitlement.label"
    private let biometricKey = "sunbeam.v2.biometric_lock"
    private let macrosKey = "sunbeam.v2.macros"

    // 离线激活码 Ed25519 公钥（Base64，后续发正式商业码时替换为生产公钥即可）
    private static let ed25519PublicKeyBase64 = "MCowBQYDK2VwAyEAu7Y8nX3zQ4jK2mP9rS6tV1wX5yZ0aB3cD8eF2gH4iJ0="

    init() {
        loadState()
    }

    private func loadState() {
        if let raw = SunbeamKeychain.read(premiumKey),
           let s = String(data: raw, encoding: .utf8) {
            isPremium = (s == "1")
        }
        licenseLabel = UserDefaults.standard.string(forKey: licenseLabelKey)
        biometricLockEnabled = UserDefaults.standard.bool(forKey: biometricKey)

        if let data = UserDefaults.standard.data(forKey: macrosKey),
           let decoded = try? JSONDecoder().decode([MacroItem].self, from: data),
           !decoded.isEmpty {
            macros = decoded
        } else {
            macros = MacroItem.defaults
        }
    }

    func canUse(_ feature: PremiumFeature) -> Bool {
        _ = feature
        return isPremium
    }

    func enableLocalPreview(_ enabled: Bool) {
        isPremium = enabled
        let label = enabled ? "本地体验已解锁" : nil
        licenseLabel = label
        if let d = (enabled ? "1" : "0").data(using: .utf8) {
            SunbeamKeychain.write(premiumKey, data: d)
        }
        if let label {
            UserDefaults.standard.set(label, forKey: licenseLabelKey)
        } else {
            UserDefaults.standard.removeObject(forKey: licenseLabelKey)
            biometricLockEnabled = false
            isAppLocked = false
            UserDefaults.standard.set(false, forKey: biometricKey)
        }
    }

    /// 验证离线 Ed25519 激活码（格式：SBPRO-<base64url_payload>.<base64url_sig>）
    func activateLicense(_ rawCode: String) -> LicenseActivationResult {
        let trimmed = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("SBPRO-") else {
            return .failure("激活码格式不正确（应以 SBPRO- 开头）")
        }
        let body = String(trimmed.dropFirst("SBPRO-".count))
        let parts = body.split(separator: ".")
        guard parts.count == 2,
              let payloadData = Self.base64URLDecode(String(parts[0])),
              let sigData = Self.base64URLDecode(String(parts[1])) else {
            return .failure("激活码内容已损坏，请检查是否复制完整")
        }
        guard let spki = Data(base64Encoded: Self.ed25519PublicKeyBase64),
              spki.count >= 32 else {
            return .failure("内置公钥配置无效")
        }
        let rawKey = spki.suffix(32)
        guard let pubKey = try? Curve25519.Signing.PublicKey(rawRepresentation: rawKey) else {
            return .failure("无法初始化验证公钥")
        }
        guard pubKey.isValidSignature(sigData, for: payloadData) else {
            return .failure("激活码签名验证失败")
        }

        let owner = (try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any])?["name"] as? String
        let label = owner.map { "已激活 · \($0)" } ?? "已激活 · 离线授权"
        isPremium = true
        licenseLabel = label
        if let d = "1".data(using: .utf8) {
            SunbeamKeychain.write(premiumKey, data: d)
        }
        UserDefaults.standard.set(label, forKey: licenseLabelKey)
        return .success("Sunbeam Premium 激活成功")
    }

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

    private static func base64URLDecode(_ input: String) -> Data? {
        var s = input
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 {
            s.append("=")
        }
        return Data(base64Encoded: s)
    }
}
