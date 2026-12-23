import Foundation

enum VideoQuality: String, Codable, CaseIterable, Identifiable {
    case eco
    case balanced
    case sharp
    case ultra

    var id: String { rawValue }
    var label: String {
        switch self {
        case .eco: return "省流"
        case .balanced: return "均衡"
        case .sharp: return "清晰"
        case .ultra: return "原画"
        }
    }
    var subtitle: String {
        switch self {
        case .eco: return "1280px · 30fps"
        case .balanced: return "1600px · 45fps"
        case .sharp: return "1920px · 60fps"
        case .ultra: return "2560px · 60fps"
        }
    }
}

enum RouteKind: String, Codable {
    case lan = "LAN"
    case tailscale = "Tailscale"
    case custom = "直连"
}

struct HostEndpoint: Hashable {
    let address: String
    let port: Int
    let kind: RouteKind
    let usesSystemTrust: Bool
    let omitPortInURL: Bool

    init(
        address: String,
        port: Int,
        kind: RouteKind,
        usesSystemTrust: Bool = false,
        omitPortInURL: Bool = false
    ) {
        self.address = address
        self.port = port
        self.kind = kind
        self.usesSystemTrust = usesSystemTrust
        self.omitPortInURL = omitPortInURL
    }

    private var formattedHost: String {
        address.contains(":") && !address.hasPrefix("[") ? "[\(address)]" : address
    }

    private var authority: String {
        omitPortInURL ? formattedHost : "\(formattedHost):\(port)"
    }

    var httpsBase: String { "https://\(authority)" }
    var wssURL: URL? { URL(string: "wss://\(authority)/ws/host") }

    static func parseCustom(_ raw: String, fallbackPort: Int) -> HostEndpoint? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lowered = trimmed.lowercased()
        let isExplicitSecureScheme = lowered.hasPrefix("https://") || lowered.hasPrefix("wss://")
        let candidateString = isExplicitSecureScheme
            ? trimmed
            : (lowered.contains("://") ? trimmed : "https://\(trimmed)")

        guard let comps = URLComponents(string: candidateString),
              let host = comps.host?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty else {
            return nil
        }

        if isExplicitSecureScheme {
            let port = comps.port ?? 443
            let omitPort = (comps.port == nil)
            return HostEndpoint(
                address: host,
                port: port,
                kind: isTailscaleIP(host) ? .tailscale : .custom,
                usesSystemTrust: true,
                omitPortInURL: omitPort
            )
        }

        let port = comps.port ?? fallbackPort
        let kind: RouteKind = isTailscaleIP(host) ? .tailscale : .custom
        return HostEndpoint(
            address: host,
            port: port,
            kind: kind,
            usesSystemTrust: false,
            omitPortInURL: false
        )
    }
}

struct HostProfile: Codable, Identifiable, Equatable {
    var id: String { hostId }
    let hostId: String
    var name: String
    var alias: String?
    var fingerprint: String
    var token: String
    var lanIps: [String]
    var tailscaleIp: String?
    var customHost: String?
    var port: Int
    var quality: VideoQuality
    var keepAwake: Bool
    var barkUrl: String?
    var ntfyUrl: String?
    var idleSecs: Int

    var displayName: String {
        if let a = alias?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty {
            return a
        }
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? hostId : n
    }

    var candidates: [HostEndpoint] {
        var list: [HostEndpoint] = []
        var seen: Set<String> = []
        func appendUnique(_ ep: HostEndpoint) {
            let key = "\(ep.address.lowercased()):\(ep.port):\(ep.usesSystemTrust):\(ep.omitPortInURL)"
            if seen.insert(key).inserted {
                list.append(ep)
            }
        }
        for ip in lanIps {
            let clean = ip.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                appendUnique(HostEndpoint(address: clean, port: port, kind: .lan))
            }
        }
        if let ts = tailscaleIp?.trimmingCharacters(in: .whitespacesAndNewlines), !ts.isEmpty {
            appendUnique(HostEndpoint(address: ts, port: port, kind: .tailscale))
        }
        if let c = customHost?.trimmingCharacters(in: .whitespacesAndNewlines),
           let ep = HostEndpoint.parseCustom(c, fallbackPort: port) {
            appendUnique(ep)
        }
        return list
    }
}

struct DiscoveredHost: Identifiable, Equatable {
    var id: String { "\(address):\(port)" }
    let hostId: String
    let name: String
    let address: String
    let port: Int
    let version: String
}

struct PairingPayload {
    let hostId: String
    let hostName: String
    let ips: [String]
    let port: Int
    let pin: String
    let fingerprint: String

    static func parse(_ raw: String) -> PairingPayload? {
        guard let comps = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              comps.scheme == "sunbeam",
              comps.host == "pair" else { return nil }
        var map: [String: String] = [:]
        for item in comps.queryItems ?? [] {
            map[item.name] = item.value ?? ""
        }
        let hostId = map["host"] ?? ""
        let pin = map["pin"] ?? ""
        let fp = map["fp"] ?? ""
        let ips = (map["ips"] ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let port = Int(map["port"] ?? "") ?? 9420
        guard !hostId.isEmpty, pin.count == 6, !ips.isEmpty, !fp.isEmpty else { return nil }
        let name = (map["name"] ?? "").isEmpty ? hostId : map["name"]!
        return PairingPayload(hostId: hostId, hostName: name, ips: ips, port: port, pin: pin, fingerprint: fp)
    }
}

struct RemoteWindow: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let processName: String
    let width: Int
    let height: Int
    let isDesktop: Bool

    enum CodingKeys: String, CodingKey {
        case id, title, width, height
        case processName = "process_name"
        case isDesktop = "is_desktop"
    }
}

struct RemotePtySession: Identifiable, Codable, Equatable {
    let id: UInt32
    let title: String
    let shell: String
    let cols: Int
    let rows: Int
}

struct SentEntry: Identifiable, Codable, Equatable {
    enum Kind: String, Codable {
        case sent = "已发送"
        case voice = "语音"
        case draft = "已清除草稿"
    }
    let id: String
    let text: String
    let kind: Kind
    let createdAt: Date
}

enum SunbeamBinary {
    static let video: UInt8 = 0x01
    static let ptyOut: UInt8 = 0x02
    static let ptyIn: UInt8 = 0x03
    static let imagePaste: UInt8 = 0x04
    static let videoAck: UInt8 = 0x05
    static let primaryDesktop = "desktop:primary"

    static func encode(type: UInt8, sessionId: UInt32, payload: Data) -> Data {
        var out = Data(capacity: 5 + payload.count)
        out.append(type)
        var be = sessionId.bigEndian
        withUnsafeBytes(of: &be) { out.append(contentsOf: $0) }
        out.append(payload)
        return out
    }

    static func decode(_ data: Data) -> (UInt8, UInt32, Data)? {
        guard data.count >= 5 else { return nil }
        let type = data[data.startIndex]
        let b0 = UInt32(data[data.startIndex + 1]) << 24
        let b1 = UInt32(data[data.startIndex + 2]) << 16
        let b2 = UInt32(data[data.startIndex + 3]) << 8
        let b3 = UInt32(data[data.startIndex + 4])
        let sid = b0 | b1 | b2 | b3
        let payload = data.subdata(in: (data.startIndex + 5)..<data.endIndex)
        return (type, sid, payload)
    }
}

func isTailscaleIP(_ ip: String) -> Bool {
    let parts = ip.split(separator: ".").compactMap { Int($0) }
    guard parts.count == 4 else { return false }
    return parts[0] == 100 && (parts[1] & 0xC0) == 64
}
