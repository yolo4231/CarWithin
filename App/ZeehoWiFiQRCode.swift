// Adapted from gyqworld/ZYNPG_JH (802bee7), AGPL-3.0-only.
import Foundation

enum ZeehoWiFiQRError: LocalizedError, Equatable {
    case empty
    case missingSSID
    case ssidTooLong
    case unsupportedAuthentication(String)
    case missingPassword
    case invalidPasswordLength

    var errorDescription: String? {
        switch self {
        case .empty:
            return "未识别到有效的二维码内容。"
        case .missingSSID:
            return "二维码中不包含 Wi-Fi 名称（ssid）。"
        case .ssidTooLong:
            return "二维码中的 Wi-Fi 名称超过 32 字节上限。"
        case .unsupportedAuthentication(let auth):
            return "不支持的企业级或特殊 Wi-Fi 认证方式（\(auth)）。"
        case .missingPassword:
            return "二维码中缺少 Wi-Fi 密码（pwd）。"
        case .invalidPasswordLength:
            return "二维码中的 Wi-Fi 密码长度不符合规范。"
        }
    }
}

/// 解析极核车机投屏二维码与标准 `WIFI:` 二维码：
struct ZeehoWiFiQRCode: Equatable {
    enum SecurityKind: String, Equatable {
        case open = "open"
        case wep = "wep"
        case wpa = "wpa2-psk"
    }

    let ssid: String
    let password: String
    let security: SecurityKind
    let rawAuth: String
    let mac: String?
    let modelID: String?
    let serialNumber: String?
    let action: String?
    let deviceName: String?

    var isOpen: Bool { security == .open }
    var isWEP: Bool { security == .wep }

    /// 脱敏日志摘要（绝不包含 Wi-Fi 密码明文）。
    var redactedSummary: String {
        var parts = ["ssid=\(ssid)", "auth=\(rawAuth.isEmpty ? security.rawValue : rawAuth)"]
        if let mac, !mac.isEmpty { parts.append("mac=\(mac)") }
        if let modelID, !modelID.isEmpty { parts.append("model=\(modelID)") }
        if let serialNumber, !serialNumber.isEmpty { parts.append("sn=\(serialNumber)") }
        return parts.joined(separator: " ")
    }

    /// 自定义 `init(raw:)` 会抑制成员初始化器的自动合成，这里显式补全供两个解析器构造使用。
    init(
        ssid: String,
        password: String,
        security: SecurityKind,
        rawAuth: String,
        mac: String? = nil,
        modelID: String? = nil,
        serialNumber: String? = nil,
        action: String? = nil,
        deviceName: String? = nil
    ) {
        self.ssid = ssid
        self.password = password
        self.security = security
        self.rawAuth = rawAuth
        self.mac = mac
        self.modelID = modelID
        self.serialNumber = serialNumber
        self.action = action
        self.deviceName = deviceName
    }

    init(raw rawInput: String) throws {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ZeehoWiFiQRError.empty }

        if trimmed.lowercased().hasPrefix("wifi:") {
            self = try Self.parseStandardWiFiQR(trimmed)
        } else {
            self = try Self.parseQueryStyleQR(trimmed)
        }
    }

    private static func parseQueryStyleQR(_ raw: String) throws -> ZeehoWiFiQRCode {
        let pairs = extractQueryPairs(from: raw)
        guard !pairs.isEmpty else { throw ZeehoWiFiQRError.missingSSID }

        func value(for keys: String...) -> String? {
            for key in keys {
                if let match = pairs.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame })?.value {
                    let cleaned = match.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleaned.isEmpty { return cleaned }
                }
            }
            return nil
        }

        let resolvedSSID = value(for: "ssid") ?? value(for: "name")
        guard let ssid = resolvedSSID, !ssid.isEmpty else {
            throw ZeehoWiFiQRError.missingSSID
        }
        guard ssid.utf8.count <= 32 else {
            throw ZeehoWiFiQRError.ssidTooLong
        }

        // 密码保留原始字符（不裁切前后空格，防止密码本身包含空格），仅过滤空串
        func rawPasswordValue(for keys: String...) -> String? {
            for key in keys {
                if let match = pairs.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame })?.value,
                   !match.isEmpty {
                    return match
                }
            }
            return nil
        }

        let pwd = rawPasswordValue(for: "pwd", "password", "pass", "passwd", "key", "p")
        let authText = value(for: "auth", "security", "encrypt", "t") ?? ""
        let normalizedAuth = authText.lowercased()

        let security = try classifySecurity(rawAuth: normalizedAuth, hasPassword: pwd != nil)
        let finalPassword = try validatePassword(pwd, for: security)

        return ZeehoWiFiQRCode(
            ssid: ssid,
            password: finalPassword,
            security: security,
            rawAuth: authText,
            mac: normalizeMAC(value(for: "mac")),
            modelID: value(for: "modelid", "model_id", "model"),
            serialNumber: value(for: "sn", "serial"),
            action: value(for: "action"),
            deviceName: value(for: "name")
        )
    }

    private static func extractQueryPairs(from raw: String) -> [(key: String, value: String)] {
        if let components = URLComponents(string: raw),
           let items = components.queryItems,
           !items.isEmpty {
            return items.map { ($0.name, $0.value ?? "") }
        }

        let querySubstring: Substring?
        if let qIndex = raw.firstIndex(of: "?"), raw.index(after: qIndex) < raw.endIndex {
            let afterQ = raw[raw.index(after: qIndex)...]
            if let hashIndex = afterQ.firstIndex(of: "#") {
                querySubstring = afterQ[..<hashIndex]
            } else {
                querySubstring = afterQ
            }
        } else if raw.range(of: "ssid=", options: .caseInsensitive) != nil {
            querySubstring = raw[...]
        } else {
            querySubstring = nil
        }

        guard let query = querySubstring, !query.isEmpty else { return [] }
        var result: [(key: String, value: String)] = []
        for segment in query.split(separator: "&", omittingEmptySubsequences: true) {
            if let eq = segment.firstIndex(of: "=") {
                let rawKey = String(segment[..<eq])
                let rawVal = String(segment[segment.index(after: eq)...])
                let key = (rawKey.removingPercentEncoding ?? rawKey).trimmingCharacters(in: .whitespacesAndNewlines)
                let val = rawVal.removingPercentEncoding ?? rawVal
                if !key.isEmpty { result.append((key, val)) }
            }
        }
        return result
    }

    private static func parseStandardWiFiQR(_ raw: String) throws -> ZeehoWiFiQRCode {
        let body = String(raw.dropFirst(5))
        var ssid = ""
        var pwd: String?
        var authText = ""

        for field in splitStandardWiFiFields(body) {
            guard let colon = field.firstIndex(of: ":"), colon > field.startIndex else { continue }
            let key = String(field[..<colon]).uppercased()
            let value = unescapeStandardWiFiValue(String(field[field.index(after: colon)...]))
            switch key {
            case "S":
                ssid = value.trimmingCharacters(in: .whitespacesAndNewlines)
            case "P":
                if !value.isEmpty { pwd = value }
            case "T":
                authText = value.trimmingCharacters(in: .whitespacesAndNewlines)
            default:
                break
            }
        }

        guard !ssid.isEmpty else { throw ZeehoWiFiQRError.missingSSID }
        guard ssid.utf8.count <= 32 else { throw ZeehoWiFiQRError.ssidTooLong }

        let security = try classifySecurity(rawAuth: authText.lowercased(), hasPassword: pwd != nil)
        let finalPassword = try validatePassword(pwd, for: security)

        return ZeehoWiFiQRCode(
            ssid: ssid,
            password: finalPassword,
            security: security,
            rawAuth: authText,
            mac: nil,
            modelID: nil,
            serialNumber: nil,
            action: nil,
            deviceName: nil
        )
    }

    private static func classifySecurity(rawAuth: String, hasPassword: Bool) throws -> SecurityKind {
        if rawAuth.contains("eap") || rawAuth.contains("enterprise") || rawAuth.contains("802.1x") {
            throw ZeehoWiFiQRError.unsupportedAuthentication(rawAuth)
        }
        if rawAuth.contains("wep") {
            return .wep
        }
        if ["open", "none", "nopass", "no"].contains(rawAuth) || (rawAuth.isEmpty && !hasPassword) {
            return .open
        }
        return .wpa
    }

    private static func validatePassword(_ password: String?, for security: SecurityKind) throws -> String {
        switch security {
        case .open:
            return ""
        case .wep:
            guard let password, !password.isEmpty else { throw ZeehoWiFiQRError.missingPassword }
            guard password.utf8.count <= 64 else { throw ZeehoWiFiQRError.invalidPasswordLength }
            return password
        case .wpa:
            guard let password, !password.isEmpty else { throw ZeehoWiFiQRError.missingPassword }
            guard (8...64).contains(password.utf8.count) else { throw ZeehoWiFiQRError.invalidPasswordLength }
            return password
        }
    }

    private static func normalizeMAC(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let decoded = (raw.removingPercentEncoding ?? raw).trimmingCharacters(in: .whitespacesAndNewlines)
        return decoded.isEmpty ? nil : decoded.uppercased()
    }

    private static func splitStandardWiFiFields(_ body: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var escaped = false
        for ch in body {
            if escaped {
                current.append("\\")
                current.append(ch)
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == ";" {
                if !current.isEmpty {
                    fields.append(current)
                    current.removeAll(keepingCapacity: true)
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { fields.append(current) }
        return fields
    }

    private static func unescapeStandardWiFiValue(_ value: String) -> String {
        var output = ""
        var iterator = value.makeIterator()
        while let ch = iterator.next() {
            if ch == "\\", let next = iterator.next() {
                output.append(next)
            } else {
                output.append(ch)
            }
        }
        return output
    }
}
