import CryptoKit
import Foundation
import Network
import Security
import UIKit

/// 自签 TLS SHA-256 指纹校验委托（同时支持会话级与任务级挑战回调，兼容跨网 WebSocket）
final class PinnedTLSDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate {
    let expectedFingerprint: String?
    let allowSystemTrust: Bool
    var capturedFingerprint: String?

    init(expectedFingerprint: String?, allowSystemTrust: Bool = false) {
        self.expectedFingerprint = expectedFingerprint?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        self.allowSystemTrust = allowSystemTrust
    }

    static func sha256Hex(of der: Data) -> String {
        let digest = SHA256.hash(data: der)
        return digest.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        handleChallenge(challenge, completionHandler: completionHandler)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        handleChallenge(challenge, completionHandler: completionHandler)
    }

    private func handleChallenge(
        _ challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        if allowSystemTrust {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        guard let trust = challenge.protectionSpace.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let der = SecCertificateCopyData(leaf) as Data
        let fp = Self.sha256Hex(of: der)
        capturedFingerprint = fp

        if let expected = expectedFingerprint {
            if fp == expected {
                completionHandler(.useCredential, URLCredential(trust: trust))
            } else {
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
        } else {
            completionHandler(.useCredential, URLCredential(trust: trust))
        }
    }
}

/// iOS Keychain 轻量安全存储
enum SunbeamKeychain {
    static func read(_ key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.sunbeam.app",
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        return status == errSecSuccess ? out as? Data : nil
    }

    static func write(_ key: String, data: Data) {
        delete(key)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.sunbeam.app",
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.sunbeam.app",
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

struct HostProbeInfo {
    let hostId: String
    let hostName: String
    let fingerprint: String
    let lanIps: [String]
    let tailscaleIp: String?
    let port: Int
}

struct RouteDiagnostic: Identifiable, Equatable {
    var id: String { "\(endpoint.kind.rawValue)-\(endpoint.address)-\(endpoint.port)" }
    let endpoint: HostEndpoint
    let rttMs: Int?
    let errorMessage: String?

    var isReachable: Bool { rttMs != nil }
}

enum ConnectionPhase: Equatable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case failed(String)
}

/// 独立后台帧解码器（非 MainActor 隔离，最新帧覆盖，避免主线程解码卡顿与 Xcode 16 并发报错）
private final class BackgroundFrameDecoder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.sunbeam.frame.decode", qos: .userInteractive)
    private let lock = NSLock()
    private var pendingData: Data?
    private var isRunning = false

    func enqueue(_ payload: Data, onDecoded: @escaping @Sendable (UIImage) -> Void) {
        lock.lock()
        pendingData = payload
        let shouldStart = !isRunning
        if shouldStart { isRunning = true }
        lock.unlock()
        guard shouldStart else { return }

        queue.async { [weak self] in
            while let self {
                self.lock.lock()
                guard let raw = self.pendingData else {
                    self.isRunning = false
                    self.lock.unlock()
                    return
                }
                self.pendingData = nil
                self.lock.unlock()

                if let img = UIImage(data: raw) {
                    let prepared = img.preparingForDisplay() ?? img
                    onDecoded(prepared)
                }
            }
        }
    }
}

/// 核心状态与直连引擎（已加固：NWConnection 持有去重、安全 NSNumber 解包、延后 mDNS 启动）
@MainActor
final class SunbeamModel: ObservableObject {
    @Published var hosts: [HostProfile] = []
    @Published var discovered: [DiscoveredHost] = []
    @Published var activeProfile: HostProfile?
    @Published var activeRoute: RouteKind?
    @Published var tailscaleRouteInfo: String?
    @Published var phase: ConnectionPhase = .disconnected
    @Published var rttMs: Int?
    @Published var routeDiagnostics: [RouteDiagnostic] = []
    @Published var isDiagnosingRoutes: Bool = false
    @Published var lastConnectionError: String?
    @Published var allowRemoteWAN: Bool = false
    @Published var keepAwake: Bool = true
    @Published var paused: Bool = false
    @Published var curtainEnabled: Bool = false
    @Published var hostElevated: Bool = false
    @Published var isUploadingImage: Bool = false
    @Published var transientNotice: String?
    @Published var notifyFeedback: String?

    @Published var windows: [RemoteWindow] = []
    @Published var activeTarget: String = SunbeamBinary.primaryDesktop
    @Published var latestFrame: UIImage?
    @Published var cursorNorm: CGPoint?

    @Published var ptySessions: [RemotePtySession] = []
    @Published var ptyBuffers: [UInt32: String] = [:]

    @Published var history: [SentEntry] = []
    @Published var draftText: String = ""
    @Published var submitEnter: Bool = true
    @Published var touchpadSensitivity: Double = 1.8

    private var wsSession: URLSession?
    private var wsTask: URLSessionWebSocketTask?
    private var activeEndpoint: HostEndpoint?
    private var pingTimer: Timer?
    private var reconnectTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var lastPongAt: Date?
    private var reconnectAttempt = 0
    private var manualDisconnect = false

    private var mdnsBrowser: NWBrowser?
    private var activeProbes: [String: NWConnection] = [:]

    private let frameDecoder = BackgroundFrameDecoder()

    private var pathMonitor: NWPathMonitor?
    private var lastNetworkSignature: String = ""
    private var pathDebounceTask: Task<Void, Never>?
    private var pausedForBackground = false
    private var consecutiveHighRttCount = 0
    private var lastHighRttNoticeAt: Date?

    private let hostsKey = "sunbeam.v2.hosts"
    private let lastHostKey = "sunbeam.v2.last_host"
    private let historyKey = "sunbeam.v2.history"
    private let draftKey = "sunbeam.v2.active_draft"
    private let deviceIdKey = "sunbeam.v2.device_id"
    private var deviceId: String = ""

    init() {
        loadPersistedState()
        // 延后到首帧渲染完毕再启动 mDNS 与重连，避免启动瞬间抢占系统权限弹窗
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self else { return }
            self.startMdnsDiscovery()
            self.startNetworkPathMonitor()
            if let profile = self.activeProfile {
                await self.connectHost(profile)
            }
        }
    }

    private func loadPersistedState() {
        if let d = SunbeamKeychain.read(deviceIdKey), let s = String(data: d, encoding: .utf8), !s.isEmpty {
            deviceId = s
        } else {
            deviceId = "ios-\(UUID().uuidString.prefix(12))"
            if let d = deviceId.data(using: .utf8) { SunbeamKeychain.write(deviceIdKey, data: d) }
        }

        if let data = SunbeamKeychain.read(hostsKey),
           let decoded = try? JSONDecoder().decode([HostProfile].self, from: data) {
            hosts = decoded
        }
        if let lastData = SunbeamKeychain.read(lastHostKey),
           let lastId = String(data: lastData, encoding: .utf8) {
            activeProfile = hosts.first { $0.hostId == lastId }
        }
        if let hData = UserDefaults.standard.data(forKey: historyKey),
           let decoded = try? JSONDecoder().decode([SentEntry].self, from: hData) {
            history = decoded
        }
        draftText = UserDefaults.standard.string(forKey: draftKey) ?? ""
    }

    private func saveHosts() {
        if let data = try? JSONEncoder().encode(hosts) {
            SunbeamKeychain.write(hostsKey, data: data)
        }
        if let id = activeProfile?.hostId, let d = id.data(using: .utf8) {
            SunbeamKeychain.write(lastHostKey, data: d)
        } else {
            SunbeamKeychain.delete(lastHostKey)
        }
    }

    func updateDraft(_ text: String) {
        draftText = text
        UserDefaults.standard.set(text, forKey: draftKey)
    }

    func recordHistory(_ text: String, kind: SentEntry.Kind) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if history.first?.text == trimmed && history.first?.kind == kind { return }
        history.insert(SentEntry(id: UUID().uuidString, text: trimmed, kind: kind, createdAt: Date()), at: 0)
        if history.count > 120 { history = Array(history.prefix(120)) }
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    func deleteHistory(_ id: String) {
        history.removeAll { $0.id == id }
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    func clearHistory() {
        history.removeAll()
        UserDefaults.standard.removeObject(forKey: historyKey)
    }

    // MARK: - mDNS 局域网发现（按 hostId 去重 + 自动超时清理）
    func startMdnsDiscovery() {
        mdnsBrowser?.cancel()
        for (_, conn) in activeProbes { conn.cancel() }
        activeProbes.removeAll()

        let params = NWParameters()
        params.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: "_sunbeam._tcp", domain: nil), using: params)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in
                self?.handleMdnsResults(results)
            }
        }
        browser.start(queue: .global(qos: .utility))
        mdnsBrowser = browser
    }

    private func handleMdnsResults(_ results: Set<NWBrowser.Result>) {
        for result in results {
            guard case let .service(name, _, _, _) = result.endpoint else { continue }
            var hostId = name
            var displayName = name
            var version = "0.1.0"
            var port = 9420
            if case let .bonjour(txt) = result.metadata {
                if let v = txt["host_id"], !v.isEmpty { hostId = v }
                if let v = txt["name"], !v.isEmpty { displayName = v }
                if let v = txt["ver"], !v.isEmpty { version = v }
                if let v = txt["port"], let p = Int(v), p > 0 { port = p }
            }

            if activeProbes[hostId] != nil { continue }

            let conn = NWConnection(to: result.endpoint, using: .tcp)
            activeProbes[hostId] = conn
            conn.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    if let path = conn.currentPath,
                       let remote = path.remoteEndpoint,
                       case let .hostPort(host, p) = remote {
                        let rawHost = "\(host)"
                        let cleanIp = rawHost.components(separatedBy: "%").first ?? rawHost
                        let resolvedPort = Int(p.rawValue)
                        Task { @MainActor in
                            guard let self else { return }
                            self.activeProbes.removeValue(forKey: hostId)?.cancel()
                            let item = DiscoveredHost(
                                hostId: hostId,
                                name: displayName,
                                address: cleanIp,
                                port: resolvedPort > 0 ? resolvedPort : port,
                                version: version
                            )
                            if let idx = self.discovered.firstIndex(where: { $0.hostId == hostId }) {
                                self.discovered[idx] = item
                            } else {
                                self.discovered.append(item)
                            }
                            self.syncDiscoveredHostLanIP(item)
                        }
                    }
                case .failed, .cancelled:
                    Task { @MainActor in
                        self?.activeProbes.removeValue(forKey: hostId)
                    }
                default:
                    break
                }
            }
            conn.start(queue: .global(qos: .utility))

            // 3 秒超时兜底释放探测连接
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                self?.activeProbes.removeValue(forKey: hostId)?.cancel()
            }
        }
    }

    private func syncDiscoveredHostLanIP(_ item: DiscoveredHost) {
        let ip = item.address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ip.isEmpty, !isTailscaleIP(ip) else { return }
        guard let idx = hosts.firstIndex(where: { $0.hostId == item.hostId }) else { return }
        var host = hosts[idx]
        if host.lanIps.first != ip {
            var nextIps = host.lanIps.filter { $0 != ip }
            nextIps.insert(ip, at: 0)
            if nextIps.count > 4 {
                nextIps = Array(nextIps.prefix(4))
            }
            host.lanIps = nextIps
            host.port = item.port
            hosts[idx] = host
            if activeProfile?.hostId == host.hostId {
                activeProfile = host
            }
            saveHosts()
        }
        if activeProfile?.hostId == host.hostId, !manualDisconnect {
            switch phase {
            case .reconnecting, .failed:
                Task { await self.connectHost(host) }
            default:
                break
            }
        }
    }

    // MARK: - 系统网络路径变化监听（Wi-Fi ↔ 5G / Tailscale 无感切换）
    private func startNetworkPathMonitor() {
        pathMonitor?.cancel()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let usesWifi = path.usesInterfaceType(.wifi)
            let usesCell = path.usesInterfaceType(.cellular)
            let usesOther = path.usesInterfaceType(.other)
            let sig = "\(path.status)-\(usesWifi)-\(usesCell)-\(usesOther)"
            Task { @MainActor [weak self] in
                self?.handleNetworkPathChange(signature: sig, isSatisfied: path.status == .satisfied, usesWifi: usesWifi)
            }
        }
        monitor.start(queue: .global(qos: .utility))
        pathMonitor = monitor
    }

    private func handleNetworkPathChange(signature: String, isSatisfied: Bool, usesWifi: Bool) {
        if lastNetworkSignature.isEmpty {
            lastNetworkSignature = signature
            return
        }
        guard signature != lastNetworkSignature else { return }
        lastNetworkSignature = signature
        guard isSatisfied, !manualDisconnect, let profile = activeProfile else { return }

        pathDebounceTask?.cancel()
        pathDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard let self, !Task.isCancelled, !self.manualDisconnect else { return }
            let latest = self.activeProfile ?? profile
            switch self.phase {
            case .reconnecting, .failed, .disconnected:
                await self.connectHost(latest)
            case .connected:
                if self.activeRoute == .lan && !usesWifi {
                    await self.connectHost(latest)
                } else if self.activeRoute != .lan && usesWifi {
                    let lanCandidates = latest.lanIps.map { HostEndpoint(address: $0, port: latest.port, kind: .lan) }
                    guard !lanCandidates.isEmpty else { return }
                    let reachableLan: (HostEndpoint, Int)? = await withTaskGroup(of: (HostEndpoint, Int?).self) { group in
                        for ep in lanCandidates {
                            group.addTask {
                                let rtt = await self.measureRtt(endpoint: ep, fingerprint: latest.fingerprint)
                                return (ep, rtt)
                            }
                        }
                        for await (ep, rtt) in group {
                            if let rtt {
                                group.cancelAll()
                                return (ep, rtt)
                            }
                        }
                        return nil
                    }
                    guard !Task.isCancelled, !self.manualDisconnect, self.phase == .connected, self.activeRoute != .lan else { return }
                    if let (ep, rtt) = reachableLan {
                        await self.connectDirectly(latest, endpoint: ep)
                        self.showNotice("已自动切换回局域网直连（\(rtt)ms）", duration: 2.5)
                    }
                }
            case .connecting:
                break
            }
        }
    }

    // MARK: - 配对与指纹探测
    func probeHost(address: String, port: Int) async throws -> HostProbeInfo {
        guard let url = URL(string: "https://\(address):\(port)/api/info") else {
            throw URLError(.badURL)
        }
        let delegate = PinnedTLSDelegate(expectedFingerprint: nil)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 5
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await session.data(from: url)
        } catch {
            throw NSError(
                domain: "Sunbeam",
                code: (error as NSError).code,
                userInfo: [NSLocalizedDescriptionKey: Self.describeError(error)]
            )
        }
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        let fp = delegate.capturedFingerprint ?? (json["fingerprint"] as? String) ?? ""
        guard !fp.isEmpty else { throw URLError(.serverCertificateUntrusted) }
        return HostProbeInfo(
            hostId: json["host_id"] as? String ?? "",
            hostName: json["host_name"] as? String ?? address,
            fingerprint: fp,
            lanIps: json["lan_ips"] as? [String] ?? [],
            tailscaleIp: json["tailscale_ip"] as? String,
            port: (json["port"] as? NSNumber)?.intValue ?? port
        )
    }

    /// 与 EntitlementManager.isPremium 实时同步，负责跨网/原画/防息屏的传输层硬门禁与优雅降级
    func syncPremiumAccess(_ isPremium: Bool) {
        let wasAllowed = allowRemoteWAN
        allowRemoteWAN = isPremium
        guard !isPremium else { return }

        if var profile = activeProfile {
            if profile.quality == .ultra {
                profile.quality = .sharp
                updateProfile(profile)
                if phase == .connected {
                    startCapture(activeTarget, quality: .sharp)
                }
            }
            if keepAwake || profile.keepAwake {
                setKeepAwake(false)
            }
            if let route = activeRoute, route != .lan, phase == .connected || phase == .connecting || phase == .reconnecting {
                if wasAllowed || activeEndpoint?.kind != .lan {
                    disconnect(manual: true)
                    showNotice("跨网远程直连为 Premium 专属，已尝试切换回局域网", duration: 3.5)
                    Task { await connectHost(profile) }
                }
            }
        } else if keepAwake {
            keepAwake = false
        }
    }

    private func effectiveCandidates(for profile: HostProfile) -> [HostEndpoint] {
        allowRemoteWAN ? profile.candidates : profile.candidates.filter { $0.kind == .lan }
    }

    func pairFromPayload(_ payload: PairingPayload, onProgress: (@MainActor (String) -> Void)? = nil) async throws {
        guard !payload.ips.isEmpty else {
            throw NSError(domain: "Sunbeam", code: -1, userInfo: [NSLocalizedDescriptionKey: "二维码中未包含主机地址"])
        }
        if !allowRemoteWAN && !hosts.isEmpty && !hosts.contains(where: { $0.hostId == payload.hostId }) {
            throw NSError(domain: "Sunbeam", code: -2, userInfo: [NSLocalizedDescriptionKey: "普通版仅支持绑定 1 台电脑，请升级 Premium 或先删除旧设备"])
        }
        let targetCandidates = allowRemoteWAN ? payload.ips : payload.ips.filter { !isTailscaleIP($0) }
        guard !targetCandidates.isEmpty else {
            throw NSError(domain: "Sunbeam", code: -3, userInfo: [NSLocalizedDescriptionKey: "跨网远程配对需升级 Sunbeam Premium"])
        }

        onProgress?("已识别「\(payload.hostName)」· 正在并行探测 \(targetCandidates.count) 个地址…")
        try Task.checkCancellation()

        var failedDiags: [RouteDiagnostic] = []
        let matchedDiag: RouteDiagnostic? = await withTaskGroup(of: RouteDiagnostic.self) { group in
            for ip in targetCandidates {
                let ep = HostEndpoint(
                    address: ip,
                    port: payload.port,
                    kind: isTailscaleIP(ip) ? .tailscale : .lan
                )
                group.addTask {
                    await self.probeEndpoint(ep, fingerprint: payload.fingerprint)
                }
            }
            for await diag in group {
                if diag.isReachable {
                    group.cancelAll()
                    return diag
                } else {
                    failedDiags.append(diag)
                }
            }
            return nil
        }

        try Task.checkCancellation()
        guard let best = matchedDiag else {
            let summary = failedDiags
                .map { "\($0.endpoint.address): \($0.errorMessage ?? "不可达")" }
                .joined(separator: "；")
            throw NSError(
                domain: "Sunbeam",
                code: -4,
                userInfo: [NSLocalizedDescriptionKey: "无法连接电脑（\(summary.isEmpty ? "全部地址超时" : summary)）"]
            )
        }

        let rttLabel = best.rttMs.map { " · \($0)ms" } ?? ""
        onProgress?("已连上 \(best.endpoint.kind.rawValue)（\(best.endpoint.address)\(rttLabel)），正在核对指纹并完成配对…")

        let profile = try await claimPairing(
            address: best.endpoint.address,
            port: payload.port,
            pin: payload.pin,
            expectedFingerprint: payload.fingerprint
        )
        try Task.checkCancellation()
        onProgress?("配对成功，正在建立加密画面通道…")
        await connectHost(profile)
    }

    func claimPairing(address: String, port: Int, pin: String, expectedFingerprint: String) async throws -> HostProfile {
        guard let url = URL(string: "https://\(address):\(port)/pair/claim") else {
            throw URLError(.badURL)
        }
        let delegate = PinnedTLSDelegate(expectedFingerprint: expectedFingerprint)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 8
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "pin": pin.trimmingCharacters(in: .whitespacesAndNewlines),
            "device_id": deviceId,
            "device_name": UIDevice.current.name,
        ])

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.badServerResponse)
        }
        guard http.statusCode == 200, (json["ok"] as? Bool) == true else {
            let rawMsg = json["message"] as? String ?? "配对失败"
            let finalMsg = http.statusCode == 401
                ? "配对 PIN 无效或已过期，请在电脑端终端按 r 刷新后重扫"
                : rawMsg
            throw NSError(domain: "Sunbeam", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: finalMsg])
        }

        let hostId = json["host_id"] as? String ?? UUID().uuidString
        let existing = hosts.first { $0.hostId == hostId }

        var lanIps = json["lan_ips"] as? [String] ?? []
        if !isTailscaleIP(address) && !lanIps.contains(address) {
            lanIps.insert(address, at: 0)
        }
        let tsIp = (json["tailscale_ip"] as? String)
            ?? (isTailscaleIP(address) ? address : existing?.tailscaleIp)

        let profile = HostProfile(
            hostId: hostId,
            name: json["host_name"] as? String ?? existing?.name ?? address,
            alias: existing?.alias,
            fingerprint: (json["fingerprint"] as? String ?? expectedFingerprint).uppercased(),
            token: json["token"] as? String ?? "",
            lanIps: lanIps,
            tailscaleIp: tsIp,
            customHost: existing?.customHost,
            port: (json["port"] as? NSNumber)?.intValue ?? port,
            quality: existing?.quality ?? .balanced,
            keepAwake: existing?.keepAwake ?? true,
            barkUrl: existing?.barkUrl,
            ntfyUrl: existing?.ntfyUrl,
            idleSecs: existing?.idleSecs ?? 8
        )
        hosts.removeAll { $0.hostId == profile.hostId }
        hosts.append(profile)
        activeProfile = profile
        saveHosts()
        return profile
    }

    static func describeError(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorTimedOut:
                return "连接超时"
            case NSURLErrorCannotConnectToHost:
                return "无法连接端口"
            case NSURLErrorNetworkConnectionLost:
                return "连接中断"
            case NSURLErrorNotConnectedToInternet:
                return "网络不可用"
            case NSURLErrorServerCertificateUntrusted, NSURLErrorSecureConnectionFailed, NSURLErrorCancelled:
                return "TLS/证书校验失败 (\(ns.code))"
            case NSURLErrorCannotFindHost:
                return "无法解析地址"
            default:
                return "(\(ns.code)) \(error.localizedDescription)"
            }
        }
        return error.localizedDescription
    }

    private func probeEndpoint(_ endpoint: HostEndpoint, fingerprint: String) async -> RouteDiagnostic {
        guard let url = URL(string: "\(endpoint.httpsBase)/api/health") else {
            return RouteDiagnostic(endpoint: endpoint, rttMs: nil, errorMessage: "地址格式无效")
        }
        let delegate = PinnedTLSDelegate(
            expectedFingerprint: endpoint.usesSystemTrust ? nil : fingerprint,
            allowSystemTrust: endpoint.usesSystemTrust
        )
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = (endpoint.kind == .lan) ? 1.5 : 5.0
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let start = Date()
        do {
            let (_, resp) = try await session.data(from: url)
            if let http = resp as? HTTPURLResponse {
                if http.statusCode == 200 {
                    let rtt = Int(Date().timeIntervalSince(start) * 1000)
                    return RouteDiagnostic(endpoint: endpoint, rttMs: rtt, errorMessage: nil)
                }
                return RouteDiagnostic(endpoint: endpoint, rttMs: nil, errorMessage: "HTTP \(http.statusCode)")
            }
            return RouteDiagnostic(endpoint: endpoint, rttMs: nil, errorMessage: "无效响应")
        } catch {
            if let captured = delegate.capturedFingerprint,
               !endpoint.usesSystemTrust,
               captured != fingerprint.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
                return RouteDiagnostic(endpoint: endpoint, rttMs: nil, errorMessage: "证书指纹不匹配")
            }
            return RouteDiagnostic(endpoint: endpoint, rttMs: nil, errorMessage: Self.describeError(error))
        }
    }

    private func measureRtt(endpoint: HostEndpoint, fingerprint: String) async -> Int? {
        await probeEndpoint(endpoint, fingerprint: fingerprint).rttMs
    }

    private func measureRtt(address: String, port: Int, fingerprint: String) async -> Int? {
        let ep = HostEndpoint(
            address: address,
            port: port,
            kind: isTailscaleIP(address) ? .tailscale : .lan
        )
        return await measureRtt(endpoint: ep, fingerprint: fingerprint)
    }

    private func pickBestEndpoint(for profile: HostProfile) async -> (HostEndpoint, Int)? {
        let candidates = effectiveCandidates(for: profile)
        guard !candidates.isEmpty else { return nil }
        return await withTaskGroup(of: (HostEndpoint, Int?).self) { group in
            for ep in candidates {
                group.addTask {
                    let rtt = await self.measureRtt(endpoint: ep, fingerprint: profile.fingerprint)
                    return (ep, rtt)
                }
            }
            for await (ep, rtt) in group {
                if let rtt {
                    group.cancelAll()
                    return (ep, rtt)
                }
            }
            return nil
        }
    }

    /// 所有探测暂时超时时的智能兜底：仅在允许跨网时优先尝试跨网线路并轮询
    private func fallbackEndpoint(for profile: HostProfile, attempt: Int) -> HostEndpoint? {
        let candidates = effectiveCandidates(for: profile)
        guard !candidates.isEmpty else { return nil }
        let wanFirst = candidates.filter { $0.kind != .lan } + candidates.filter { $0.kind == .lan }
        let ordered = wanFirst.isEmpty ? candidates : wanFirst
        let index = abs(attempt) % ordered.count
        return ordered[index]
    }

    // MARK: - Smart Dial + WSS
    func connectHost(_ profile: HostProfile) async {
        disconnect(manual: true)
        manualDisconnect = false
        activeProfile = profile
        keepAwake = allowRemoteWAN ? profile.keepAwake : false
        saveHosts()
        phase = .connecting
        reconnectAttempt = 0

        let candidates = effectiveCandidates(for: profile)
        guard !candidates.isEmpty else {
            let msg = !allowRemoteWAN && !profile.candidates.isEmpty
                ? "跨网远程直连需升级 Sunbeam Premium"
                : "没有可用的主机地址"
            lastConnectionError = msg
            phase = .failed(msg)
            return
        }

        let best = await pickBestEndpoint(for: profile)
        guard let chosen = best?.0 ?? fallbackEndpoint(for: profile, attempt: 0) else {
            let msg = !allowRemoteWAN ? "跨网远程直连需升级 Sunbeam Premium" : "没有可用的主机地址"
            lastConnectionError = msg
            phase = .failed(msg)
            return
        }
        activeRoute = chosen.kind
        activeEndpoint = chosen
        rttMs = best?.1
        openWebSocket(profile: profile, endpoint: chosen)
    }

    /// 逐路测速诊断全部候选地址并选最优线路连接（供「主机网络与线路」页面调用）
    func diagnoseAndConnect(_ profile: HostProfile) async {
        disconnect(manual: true)
        manualDisconnect = false
        activeProfile = profile
        keepAwake = allowRemoteWAN ? profile.keepAwake : false
        saveHosts()
        phase = .connecting
        reconnectAttempt = 0
        lastConnectionError = nil

        let allCandidates = profile.candidates
        guard !allCandidates.isEmpty else {
            routeDiagnostics = []
            phase = .failed("没有可用的主机地址")
            return
        }

        isDiagnosingRoutes = true
        var results: [RouteDiagnostic] = []
        await withTaskGroup(of: RouteDiagnostic.self) { group in
            for ep in allCandidates {
                if ep.kind != .lan && !allowRemoteWAN {
                    results.append(RouteDiagnostic(endpoint: ep, rttMs: nil, errorMessage: "需升级 Premium"))
                    continue
                }
                group.addTask {
                    await self.probeEndpoint(ep, fingerprint: profile.fingerprint)
                }
            }
            for await diag in group {
                results.append(diag)
            }
        }
        results.sort { lhs, rhs in
            switch (lhs.rttMs, rhs.rttMs) {
            case let (l?, r?): return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            default: return lhs.endpoint.kind.rawValue > rhs.endpoint.kind.rawValue
            }
        }
        routeDiagnostics = results
        isDiagnosingRoutes = false

        if let best = results.first(where: { $0.isReachable }) {
            activeRoute = best.endpoint.kind
            activeEndpoint = best.endpoint
            rttMs = best.rttMs
            openWebSocket(profile: profile, endpoint: best.endpoint)
        } else if let chosen = fallbackEndpoint(for: profile, attempt: 0) {
            lastConnectionError = results.first?.errorMessage ?? "所有线路探测超时"
            activeRoute = chosen.kind
            activeEndpoint = chosen
            rttMs = nil
            openWebSocket(profile: profile, endpoint: chosen)
        } else {
            let msg = "跨网远程直连需升级 Sunbeam Premium"
            lastConnectionError = msg
            phase = .failed(msg)
        }
    }

    /// 跳过 LAN，强制通过指定线路（如 Tailscale）测速并建立连接
    func connectDirectly(_ profile: HostProfile, endpoint: HostEndpoint) async {
        if endpoint.kind != .lan && !allowRemoteWAN {
            let msg = "跨网远程直连需升级 Sunbeam Premium"
            lastConnectionError = msg
            routeDiagnostics = [RouteDiagnostic(endpoint: endpoint, rttMs: nil, errorMessage: "需升级 Premium")]
            showNotice(msg, duration: 3.0)
            return
        }
        disconnect(manual: true)
        manualDisconnect = false
        activeProfile = profile
        keepAwake = allowRemoteWAN ? profile.keepAwake : false
        saveHosts()
        phase = .connecting
        reconnectAttempt = 0
        lastConnectionError = nil
        isDiagnosingRoutes = true

        let diag = await probeEndpoint(endpoint, fingerprint: profile.fingerprint)
        routeDiagnostics = [diag]
        isDiagnosingRoutes = false

        activeRoute = endpoint.kind
        activeEndpoint = endpoint
        rttMs = diag.rttMs
        if !diag.isReachable {
            lastConnectionError = diag.errorMessage
        }
        openWebSocket(profile: profile, endpoint: endpoint)
    }

    private func openWebSocket(profile: HostProfile, endpoint: HostEndpoint) {
        guard let url = endpoint.wssURL else {
            lastConnectionError = "无效的 WebSocket 地址"
            phase = .failed("无效的 WebSocket 地址")
            return
        }
        activeEndpoint = endpoint
        activeRoute = endpoint.kind
        let delegate = PinnedTLSDelegate(
            expectedFingerprint: endpoint.usesSystemTrust ? nil : profile.fingerprint,
            allowSystemTrust: endpoint.usesSystemTrust
        )
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = (endpoint.kind == .lan) ? 4.0 : 8.0
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        wsSession = session
        let task = session.webSocketTask(with: url)
        task.maximumMessageSize = 16 * 1024 * 1024
        wsTask = task
        task.resume()

        sendJSON([
            "type": "auth",
            "token": profile.token,
            "device_name": UIDevice.current.name,
        ])
        receiveLoop(task: task, profile: profile, endpoint: endpoint)
    }

    private func receiveLoop(task: URLSessionWebSocketTask, profile: HostProfile, endpoint: HostEndpoint) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.wsTask === task else { return }
                switch result {
                case .success(let message):
                    switch message {
                    case .data(let data):
                        self.handleBinaryFrame(data)
                    case .string(let text):
                        self.handleTextFrame(text)
                    @unknown default:
                        break
                    }
                    self.receiveLoop(task: task, profile: profile, endpoint: endpoint)
                case .failure(let error):
                    self.lastConnectionError = Self.describeError(error)
                    self.handleSocketLost(profile: profile, endpoint: endpoint)
                }
            }
        }
    }

    private var currentRouteKey: String {
        switch activeRoute {
        case .lan: return "lan"
        case .tailscale: return "tailscale"
        case .custom: return "custom"
        case nil: return "custom"
        }
    }

    private func handleBinaryFrame(_ data: Data) {
        guard let (type, sid, payload) = SunbeamBinary.decode(data) else { return }
        if type == SunbeamBinary.video {
            // 立即回传轻量 ACK 释放桌面端流控窗口，防止弱网/中继队头阻塞
            let ack = SunbeamBinary.encode(type: SunbeamBinary.videoAck, sessionId: sid, payload: Data())
            wsTask?.send(.data(ack)) { _ in }
            enqueueFrameDecode(payload)
        } else if type == SunbeamBinary.ptyOut {
            let chunk = String(decoding: payload, as: UTF8.self)
            var current = ptyBuffers[sid] ?? ""
            current.append(chunk)
            if current.count > 40_000 {
                current = String(current.suffix(32_000))
            }
            ptyBuffers[sid] = current
        }
    }

    private func enqueueFrameDecode(_ payload: Data) {
        frameDecoder.enqueue(payload) { [weak self] decoded in
            Task { @MainActor [weak self] in
                self?.latestFrame = decoded
            }
        }
    }

    private func handleTextFrame(_ text: String) {
        guard let data = text.data(using: .utf8),
              let map = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = map["type"] as? String else { return }

        switch type {
        case "auth.ok":
            phase = .connected
            lastConnectionError = nil
            reconnectAttempt = 0
            lastPongAt = Date()
            keepAwake = map["keep_awake"] as? Bool ?? keepAwake
            paused = map["paused"] as? Bool ?? false
            hostElevated = map["elevated"] as? Bool ?? hostElevated
            curtainEnabled = map["curtain_enabled"] as? Bool ?? curtainEnabled
            if let tsRoute = map["tailscale_route"] as? String, !tsRoute.isEmpty {
                tailscaleRouteInfo = tsRoute
            } else if activeRoute == .lan {
                tailscaleRouteInfo = nil
            }
            pausedForBackground = false
            consecutiveHighRttCount = 0
            if var profile = activeProfile {
                var changed = false
                if let serverLan = map["lan_ips"] as? [String], !serverLan.isEmpty, serverLan != profile.lanIps {
                    profile.lanIps = serverLan
                    changed = true
                }
                if let serverTsRaw = map["tailscale_ip"] as? String {
                    let cleanTs = serverTsRaw.trimmingCharacters(in: .whitespacesAndNewlines)
                    let nextTs = cleanTs.isEmpty ? nil : cleanTs
                    if nextTs != profile.tailscaleIp {
                        profile.tailscaleIp = nextTs
                        changed = true
                    }
                }
                if changed {
                    updateProfile(profile)
                }
            }
            startPingTimer()
            startCapture(activeTarget, quality: activeProfile?.quality ?? .balanced)
        case "auth.error":
            manualDisconnect = true
            phase = .failed(map["message"] as? String ?? "认证失败，请重新配对")
            stopPingTimer()
        case "window.list.result":
            if let arr = map["windows"],
               let raw = try? JSONSerialization.data(withJSONObject: arr),
               let decoded = try? JSONDecoder().decode([RemoteWindow].self, from: raw) {
                windows = decoded
            }
        case "pty.list.result":
            if let arr = map["sessions"],
               let raw = try? JSONSerialization.data(withJSONObject: arr),
               let decoded = try? JSONDecoder().decode([RemotePtySession].self, from: raw) {
                ptySessions = decoded
            }
        case "pty.created":
            if let obj = map["session"],
               let raw = try? JSONSerialization.data(withJSONObject: obj),
               let decoded = try? JSONDecoder().decode(RemotePtySession.self, from: raw) {
                ptySessions.append(decoded)
            }
        case "pty.closed":
            if let id = (map["id"] as? NSNumber)?.uint32Value {
                ptySessions.removeAll { $0.id == id }
                ptyBuffers.removeValue(forKey: id)
            }
        case "cursor.pos":
            if let nx = (map["nx"] as? NSNumber)?.doubleValue,
               let ny = (map["ny"] as? NSNumber)?.doubleValue {
                cursorNorm = CGPoint(x: nx, y: ny)
            }
        case "host.status":
            keepAwake = map["keep_awake"] as? Bool ?? keepAwake
            paused = map["paused"] as? Bool ?? paused
            hostElevated = map["elevated"] as? Bool ?? hostElevated
            curtainEnabled = map["curtain_enabled"] as? Bool ?? curtainEnabled
        case "error":
            if let msg = map["message"] as? String, !msg.isEmpty {
                showNotice(msg)
            }
        case "notify.result":
            notifyFeedback = map["message"] as? String
        case "image.paste.result":
            isUploadingImage = false
            if let msg = map["message"] as? String, !msg.isEmpty {
                showNotice(msg, duration: 3.5)
            }
        case "clipboard.result":
            let ok = map["ok"] as? Bool ?? false
            let msg = map["message"] as? String ?? (ok ? "剪贴板同步成功" : "剪贴板同步失败")
            if ok, let remoteText = map["text"] as? String {
                UIPasteboard.general.string = remoteText
                showNotice("已复制电脑剪贴板到手机（\(remoteText.count) 字）", duration: 3.0)
            } else {
                showNotice(msg, duration: 3.0)
            }
        case "pong":
            lastPongAt = Date()
            if let tsRoute = map["tailscale_route"] as? String, !tsRoute.isEmpty {
                tailscaleRouteInfo = tsRoute
            } else if activeRoute == .lan {
                tailscaleRouteInfo = nil
            }
            if let ts = (map["ts"] as? NSNumber)?.int64Value {
                let now = Int64(Date().timeIntervalSince1970 * 1000)
                let computed = max(0, min(9999, Int(now - ts)))
                rttMs = computed
                sendJSON([
                    "type": "network.hint",
                    "route": currentRouteKey,
                    "rtt_ms": computed,
                ])
                if activeRoute != .lan {
                    if computed > 350 {
                        consecutiveHighRttCount += 1
                        let canNotify = lastHighRttNoticeAt.map { Date().timeIntervalSince($0) > 60 } ?? true
                        if consecutiveHighRttCount >= 3 && canNotify {
                            lastHighRttNoticeAt = Date()
                            let relayText: String
                            if let info = tailscaleRouteInfo, info.hasPrefix("relay:") {
                                relayText = "（当前中继 \(info.replacingOccurrences(of: "relay:", with: ""))）"
                            } else {
                                relayText = ""
                            }
                            showNotice("跨网延迟偏高\(relayText)，已自动优化帧率；建议重连 Tailscale 或切「省流」画质", duration: 5.0)
                        }
                    } else if computed <= 250 {
                        consecutiveHighRttCount = 0
                    }
                } else {
                    consecutiveHighRttCount = 0
                }
            }
        default:
            break
        }
    }

    func showNotice(_ message: String, duration: TimeInterval = 5.0) {
        noticeTask?.cancel()
        transientNotice = message
        noticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if self?.transientNotice == message {
                self?.transientNotice = nil
            }
        }
    }

    func dismissNotice() {
        noticeTask?.cancel()
        transientNotice = nil
    }

    func handleAppEnteredBackground() {
        guard phase == .connected else { return }
        pausedForBackground = true
        stopCapture()
    }

    func handleAppBecameActive() {
        guard let profile = activeProfile else { return }
        switch phase {
        case .disconnected, .failed, .reconnecting:
            Task { await connectHost(profile) }
        case .connected:
            if pausedForBackground {
                pausedForBackground = false
                startCapture(activeTarget)
            }
            let stale = lastPongAt.map { Date().timeIntervalSince($0) > 4.0 } ?? true
            if stale {
                let checkMark = lastPongAt
                sendJSON(["type": "ping", "ts": Int64(Date().timeIntervalSince1970 * 1000)])
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard let self, self.phase == .connected, !self.manualDisconnect else { return }
                    if self.lastPongAt == checkMark {
                        let ep = self.activeEndpoint ?? profile.candidates.first
                        if let ep {
                            self.handleSocketLost(profile: profile, endpoint: ep)
                        }
                    }
                }
            }
        case .connecting:
            break
        }
    }

    private func handleSocketLost(profile: HostProfile, endpoint: HostEndpoint) {
        stopPingTimer()
        wsTask = nil
        wsSession?.invalidateAndCancel()
        wsSession = nil
        guard !manualDisconnect else { return }

        phase = .reconnecting
        let delays = [1, 2, 4, 8]
        let sec = delays[min(reconnectAttempt, delays.count - 1)]
        reconnectAttempt += 1
        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(sec) * 1_000_000_000)
            guard let self, !Task.isCancelled, !self.manualDisconnect else { return }
            let latestProfile = self.activeProfile ?? profile
            let best = await self.pickBestEndpoint(for: latestProfile)
            guard let chosen = best?.0 ?? self.fallbackEndpoint(for: latestProfile, attempt: self.reconnectAttempt) else {
                let msg = !self.allowRemoteWAN ? "跨网远程直连需升级 Sunbeam Premium" : "没有可用的主机地址"
                self.lastConnectionError = msg
                self.phase = .failed(msg)
                return
            }
            if let rtt = best?.1 {
                self.rttMs = rtt
            }
            guard !Task.isCancelled, !self.manualDisconnect else { return }
            self.openWebSocket(profile: latestProfile, endpoint: chosen)
        }
    }

    private func startPingTimer() {
        stopPingTimer()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.phase == .connected, !self.manualDisconnect else { return }
                if let last = self.lastPongAt, Date().timeIntervalSince(last) > 9.0,
                   let profile = self.activeProfile {
                    let ep = self.activeEndpoint ?? profile.candidates.first
                    if let ep {
                        self.lastConnectionError = "心跳超时，正在重连…"
                        self.handleSocketLost(profile: profile, endpoint: ep)
                        return
                    }
                }
                self.sendJSON(["type": "ping", "ts": Int64(Date().timeIntervalSince1970 * 1000)])
            }
        }
    }

    private func stopPingTimer() {
        pingTimer?.invalidate()
        pingTimer = nil
    }

    func disconnect(manual: Bool) {
        manualDisconnect = manual
        stopPingTimer()
        reconnectTask?.cancel()
        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil
        wsSession?.invalidateAndCancel()
        wsSession = nil
        if manual {
            phase = .disconnected
            latestFrame = nil
        }
    }

    func sendJSON(_ dict: [String: Any]) {
        guard let wsTask,
              let data = try? JSONSerialization.data(withJSONObject: dict),
              let str = String(data: data, encoding: .utf8) else { return }
        wsTask.send(.string(str)) { [weak self] error in
            guard let error else { return }
            Task { @MainActor [weak self] in
                guard let self,
                      self.wsTask === wsTask,
                      self.phase == .connected,
                      !self.manualDisconnect,
                      let profile = self.activeProfile else { return }
                let ep = self.activeEndpoint ?? profile.candidates.first
                if let ep {
                    self.showNotice("连接中断，正在重新连接… (\(error.localizedDescription))", duration: 3.0)
                    self.handleSocketLost(profile: profile, endpoint: ep)
                }
            }
        }
    }

    func refreshWindows() { sendJSON(["type": "window.list"]) }

    func startCapture(_ target: String, quality: VideoQuality? = nil) {
        activeTarget = target
        let q = quality ?? activeProfile?.quality ?? .balanced
        sendJSON([
            "type": "capture.start",
            "target": target,
            "quality": q.rawValue,
            "route": currentRouteKey,
            "flow_control": true,
        ])
    }

    func stopCapture() {
        sendJSON(["type": "capture.stop"])
    }

    func sendMouse(
        kind: String,
        nx: Double? = nil,
        ny: Double? = nil,
        dx: Double? = nil,
        dy: Double? = nil,
        button: String? = nil,
        delta: Int? = nil
    ) {
        var msg: [String: Any] = ["type": "input.mouse", "kind": kind, "target": activeTarget]
        if let nx { msg["nx"] = nx }
        if let ny { msg["ny"] = ny }
        if let dx { msg["dx"] = dx }
        if let dy { msg["dy"] = dy }
        if let button { msg["button"] = button }
        if let delta { msg["delta"] = delta }
        sendJSON(msg)
    }

    func sendKey(vk: Int, modifiers: [String] = []) {
        sendJSON(["type": "input.key", "target": activeTarget, "vk": vk, "modifiers": modifiers])
    }

    func sendText(_ text: String, submitEnter: Bool) {
        sendJSON(["type": "input.text", "target": activeTarget, "text": text, "submit_enter": submitEnter])
    }

    func sendImagePaste(_ image: UIImage, caption: String?, submitEnter: Bool) {
        guard let wsTask, phase == .connected else {
            showNotice("当前未连接到电脑，无法上传图片", duration: 3.5)
            return
        }
        let target = activeTarget
        let trimmedCaption = caption?.trimmingCharacters(in: .whitespacesAndNewlines)
        isUploadingImage = true

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let imageData = Self.encodeNormalizedImage(image, maxLongSide: 1920) else {
                await MainActor.run {
                    self?.isUploadingImage = false
                    self?.showNotice("图片编码失败，请重试", duration: 3.0)
                }
                return
            }
            var meta: [String: Any] = [
                "target": target,
                "submit_enter": submitEnter,
            ]
            if let cap = trimmedCaption, !cap.isEmpty {
                meta["caption"] = cap
            }
            guard let metaData = try? JSONSerialization.data(withJSONObject: meta) else {
                await MainActor.run {
                    self?.isUploadingImage = false
                    self?.showNotice("构造图片参数失败", duration: 3.0)
                }
                return
            }
            var body = Data(capacity: 4 + metaData.count + imageData.count)
            var metaLenBE = UInt32(metaData.count).bigEndian
            withUnsafeBytes(of: &metaLenBE) { body.append(contentsOf: $0) }
            body.append(metaData)
            body.append(imageData)

            let frame = SunbeamBinary.encode(type: SunbeamBinary.imagePaste, sessionId: 0, payload: body)
            await MainActor.run { [weak self] in
                guard let self else { return }
                wsTask.send(.data(frame)) { [weak self] error in
                    guard let error else { return }
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.isUploadingImage = false
                        self.showNotice("图片发送失败：\(error.localizedDescription)", duration: 3.5)
                    }
                }
            }
        }
    }

    nonisolated private static func encodeNormalizedImage(_ image: UIImage, maxLongSide: CGFloat) -> Data? {
        let pixelSize = CGSize(width: max(1, image.size.width * image.scale), height: max(1, image.size.height * image.scale))
        let longSide = max(pixelSize.width, pixelSize.height)
        let target: CGSize
        if longSide > maxLongSide, longSide > 0 {
            let ratio = maxLongSide / longSide
            target = CGSize(width: floor(pixelSize.width * ratio), height: floor(pixelSize.height * ratio))
        } else {
            target = pixelSize
        }
        // 始终通过 UIGraphicsImageRenderer 重绘，烤正 iPhone 照片 EXIF 旋转方向
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let normalized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return normalized.jpegData(compressionQuality: 0.84) ?? normalized.pngData()
    }

    func createPty(shell: String = "powershell.exe") {
        sendJSON(["type": "pty.create", "shell": shell, "cols": 80, "rows": 24])
    }

    func subscribePty(_ id: UInt32) { sendJSON(["type": "pty.subscribe", "id": id]) }
    func closePty(_ id: UInt32) { sendJSON(["type": "pty.close", "id": id]) }

    func sendPtyInput(_ id: UInt32, text: String) {
        guard let wsTask, let bytes = text.data(using: .utf8) else { return }
        let frame = SunbeamBinary.encode(type: SunbeamBinary.ptyIn, sessionId: id, payload: bytes)
        wsTask.send(.data(frame)) { _ in }
    }

    func setKeepAwake(_ enabled: Bool) {
        keepAwake = enabled
        sendJSON(["type": "power.keep_awake", "enabled": enabled])
        if var p = activeProfile {
            p.keepAwake = enabled
            updateProfile(p)
        }
    }

    func setCurtain(_ enabled: Bool) {
        curtainEnabled = enabled
        sendJSON(["type": "curtain.set", "enabled": enabled])
    }

    func lockHostScreen() {
        sendJSON(["type": "power.lock"])
    }

    func pullHostClipboard() {
        sendJSON(["type": "clipboard.pull"])
    }

    func pushClipboardToHost(_ text: String) {
        sendJSON(["type": "clipboard.push", "text": text])
    }

    func updateNotifyConfig(barkUrl: String?, ntfyUrl: String?) {
        var msg: [String: Any] = ["type": "notify.config"]
        if let b = barkUrl, !b.isEmpty { msg["bark_url"] = b }
        if let n = ntfyUrl, !n.isEmpty { msg["ntfy_url"] = n }
        sendJSON(msg)
        if var p = activeProfile {
            p.barkUrl = barkUrl
            p.ntfyUrl = ntfyUrl
            updateProfile(p)
        }
    }

    func sendNotifyTest() {
        notifyFeedback = nil
        sendJSON(["type": "notify.test"])
    }

    func updateProfile(_ updated: HostProfile) {
        if let idx = hosts.firstIndex(where: { $0.hostId == updated.hostId }) {
            hosts[idx] = updated
        }
        if activeProfile?.hostId == updated.hostId {
            activeProfile = updated
        }
        saveHosts()
    }

    func removeHost(_ hostId: String) {
        hosts.removeAll { $0.hostId == hostId }
        if activeProfile?.hostId == hostId {
            disconnect(manual: true)
            activeProfile = nil
            activeRoute = nil
        }
        saveHosts()
    }
}
