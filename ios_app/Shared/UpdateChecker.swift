import Foundation

/// 应用更新信息模型
struct AppUpdateInfo: Equatable {
    let latestVersion: String
    let releaseNotes: String
    let downloadURL: URL
    let sourceLabel: String
}

/// 检查更新状态
enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate
    case available(AppUpdateInfo)
    case failed(String)
}

/// 零依赖内置更新检查器
/// - 正式 App Store 包：查询 Apple iTunes Lookup 接口
/// - 自签预览包（SUNBEAM_PREVIEW_STORE）：查询 GitHub Releases API
@MainActor
final class UpdateChecker: ObservableObject {
    @Published private(set) var state: UpdateCheckState = .idle

    static let githubActionsURL = URL(string: "https://github.com/Chenchu0o0/Sunbeam/actions")!
    static let githubReleasesURL = URL(string: "https://github.com/Chenchu0o0/Sunbeam/releases")!

    private var didSilentCheck = false

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.1"
    }

    var currentBuild: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }

    var hasUpdate: Bool {
        if case .available = state { return true }
        return false
    }

    var availableUpdate: AppUpdateInfo? {
        if case .available(let info) = state { return info }
        return nil
    }

    /// App 启动静默检查（每个生命周期只跑一次，仅发现新版本时更新状态以显示设置红点，不弹窗打扰）
    func checkSilentlyIfNeeded() async {
        guard !didSilentCheck else { return }
        didSilentCheck = true
        if let info = try? await fetchUpdateInfo() {
            state = .available(info)
        }
    }

    /// 用户手动点击「检查更新」
    func checkManually() async {
        if case .checking = state { return }
        state = .checking
        do {
            if let info = try await fetchUpdateInfo() {
                state = .available(info)
            } else {
                state = .upToDate
            }
        } catch {
            state = .failed("检查失败：\(error.localizedDescription)")
        }
    }

    private func fetchUpdateInfo() async throws -> AppUpdateInfo? {
        #if SUNBEAM_PREVIEW_STORE
        return try await fetchFromGitHubReleases()
        #else
        return try await fetchFromAppStore()
        #endif
    }

    #if SUNBEAM_PREVIEW_STORE
    private struct GitHubReleaseResponse: Decodable {
        let tagName: String
        let body: String?
        let htmlUrl: String

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case body
            case htmlUrl = "html_url"
        }
    }

    private func fetchFromGitHubReleases() async throws -> AppUpdateInfo? {
        guard let url = URL(string: "https://api.github.com/repos/Chenchu0o0/Sunbeam/releases/latest") else {
            return nil
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Sunbeam-iOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        // 尚未发布 GitHub Release 时视为当前已是最新版本
        if http.statusCode == 404 {
            return nil
        }
        guard (200...299).contains(http.statusCode) else {
            throw NSError(
                domain: "SunbeamUpdate",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"]
            )
        }

        let release = try JSONDecoder().decode(GitHubReleaseResponse.self, from: data)
        let remoteVer = Self.normalizedVersion(release.tagName)
        guard Self.isNewerVersion(remoteVer, than: currentVersion) else {
            return nil
        }
        let targetURL = URL(string: release.htmlUrl) ?? Self.githubReleasesURL
        let notes = release.body?.trimmingCharacters(in: .whitespacesAndNewlines)
        return AppUpdateInfo(
            latestVersion: remoteVer,
            releaseNotes: (notes?.isEmpty == false) ? notes! : "发现新版本，前往 GitHub Releases 查看并下载最新构建。",
            downloadURL: targetURL,
            sourceLabel: "GitHub Releases"
        )
    }
    #else
    private struct ITunesLookupResponse: Decodable {
        let results: [ITunesAppItem]
    }

    private struct ITunesAppItem: Decodable {
        let version: String
        let releaseNotes: String?
        let trackViewUrl: String
    }

    private func fetchFromAppStore() async throws -> AppUpdateInfo? {
        let bundleId = Bundle.main.bundleIdentifier ?? "com.sunbeam.app"
        guard var comps = URLComponents(string: "https://itunes.apple.com/lookup") else {
            return nil
        }
        comps.queryItems = [
            URLQueryItem(name: "bundleId", value: bundleId),
            URLQueryItem(name: "country", value: "cn"),
        ]
        guard let url = comps.url else { return nil }

        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10))
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        let lookup = try JSONDecoder().decode(ITunesLookupResponse.self, from: data)
        guard let app = lookup.results.first else { return nil }

        let remoteVer = Self.normalizedVersion(app.version)
        guard Self.isNewerVersion(remoteVer, than: currentVersion),
              let storeURL = URL(string: app.trackViewUrl) else {
            return nil
        }
        let notes = app.releaseNotes?.trimmingCharacters(in: .whitespacesAndNewlines)
        return AppUpdateInfo(
            latestVersion: remoteVer,
            releaseNotes: (notes?.isEmpty == false) ? notes! : "发现新版本，前往 App Store 更新以获得最新体验。",
            downloadURL: storeURL,
            sourceLabel: "App Store"
        )
    }
    #endif

    static func normalizedVersion(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        return s
    }

    static func isNewerVersion(_ remote: String, than local: String) -> Bool {
        let rParts = normalizedVersion(remote).split(separator: ".").map { Int($0) ?? 0 }
        let lParts = normalizedVersion(local).split(separator: ".").map { Int($0) ?? 0 }
        let maxCount = max(rParts.count, lParts.count)
        for idx in 0..<maxCount {
            let rv = idx < rParts.count ? rParts[idx] : 0
            let lv = idx < lParts.count ? lParts[idx] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }
}
