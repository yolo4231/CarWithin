import CryptoKit
import Foundation
import Security

/// Imports a local test identity once, then keeps it in this device's Keychain.
/// It makes a best-effort attempt to remove the raw private-key staging file.
enum AccessoryIdentityStore {
    private static let service = "local.tds.carkit.mfi-identity"
    private static let legacyService = "local.zynpg.jh.mfi-identity"
    private static let chainAccount = "certificate-chain"
    private static let leafAccount = "leaf-certificate"
    private static let maximumIdentityFileSize = 65_536

    static func loadAvailableFromKeychain() throws -> AccessoryIdentity {
        if let current = try? load(service: service) { return current }
        return try load(service: legacyService)
    }

    private static func load(service: String) throws -> AccessoryIdentity {
        let chain = try readData(account: chainAccount, service: service)
        let leaf = try readData(account: leafAccount, service: service)
        let key = try readPrivateKey(service: service)
        return try AccessoryIdentity(certificateChain: chain, leafCertificate: leaf, privateKey: key)
    }

    /// Loads an MFi identity bundled inside the app (certificate.p7b, leaf.cer, private.x963).
    /// Used so a sideloaded build works without a per-device import step.
    static func loadFromBundle() throws -> AccessoryIdentity {
        guard let chainURL = Bundle.main.url(forResource: "certificate", withExtension: "p7b"),
              let leafURL = Bundle.main.url(forResource: "leaf", withExtension: "cer"),
              let keyURL = Bundle.main.url(forResource: "private", withExtension: "x963") else {
            throw StoreError.identityMissing
        }
        let chain = try readBounded(chainURL)
        let leaf = try readBounded(leafURL)
        var keyData = try readBounded(keyURL)
        defer { keyData.resetBytes(in: 0..<keyData.count) }
        return try AccessoryIdentity(certificateChain: chain, leafCertificate: leaf, privateKeyX963: keyData)
    }

    static func importFromDocuments() throws -> AccessoryIdentity {
        let directory = try stagingDirectory()
        let chainURL = directory.appendingPathComponent("certificate.p7b")
        let leafURL = directory.appendingPathComponent("leaf.cer")
        let keyURL = directory.appendingPathComponent("private.x963")
        defer { try? FileManager.default.removeItem(at: keyURL) }

        let chain = try readBounded(chainURL)
        let leaf = try readBounded(leafURL)
        var keyData = try readBounded(keyURL)
        defer { keyData.resetBytes(in: 0..<keyData.count) }

        let identity = try persist(chain: chain, leaf: leaf, privateKeyX963: keyData)
        try? FileManager.default.removeItem(at: chainURL)
        try? FileManager.default.removeItem(at: leafURL)
        try? FileManager.default.removeItem(at: directory)
        return identity
    }

    static func importFromURLs(_ urls: [URL]) throws -> AccessoryIdentity {
        guard !urls.isEmpty else { throw StoreError.identityMissing }
        let scopedURLs = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scopedURLs.forEach { $0.stopAccessingSecurityScopedResource() } }

        let files: [URL]
        if urls.count == 1, let folder = urls.first,
           try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
            files = try FileManager.default.contentsOfDirectory(at: folder,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: [.skipsHiddenFiles])
        } else {
            files = urls
        }
        let byName = Dictionary(files.map { ($0.lastPathComponent.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        return try importFileMap(byName)
    }

    static func deleteStoredIdentity() {
        SecItemDelete(privateKeyQuery() as CFDictionary)
        for account in [chainAccount, leafAccount] {
            SecItemDelete(dataQuery(account: account) as CFDictionary)
        }
    }

    private static func importFileMap(_ files: [String: URL]) throws -> AccessoryIdentity {
        guard let chainURL = files["certificate.p7b"] ?? files.first(where: { $0.key.hasSuffix(".p7b") })?.value else {
            throw StoreError.invalidStagingFile("certificate.p7b")
        }
        let chain = try readBounded(chainURL)

        var x963: Data
        if let x963URL = files["private.x963"] ?? files.first(where: { $0.key.hasSuffix(".x963") })?.value {
            x963 = try readBounded(x963URL)
        } else if let pk8URL = files["identity.pk8"] ?? files.first(where: { $0.key.hasSuffix(".pk8") })?.value {
            var pk8 = try readBounded(pk8URL)
            defer { pk8.resetBytes(in: 0..<pk8.count) }
            x963 = try convertPKCS8ToX963(pk8)
        } else {
            throw StoreError.invalidStagingFile("identity.pk8 或 private.x963")
        }
        defer { x963.resetBytes(in: 0..<x963.count) }

        let leaf: Data
        if let leafURL = files["leaf.cer"] ?? files.first(where: { $0.key.hasSuffix(".cer") || $0.key.hasSuffix(".der") })?.value {
            leaf = try readBounded(leafURL)
        } else {
            leaf = try extractMatchingLeafCertificate(from: chain, matchingX963: x963)
        }

        return try persist(chain: chain, leaf: leaf, privateKeyX963: x963)
    }

    private static func persist(chain: Data, leaf: Data, privateKeyX963: Data) throws -> AccessoryIdentity {
        _ = try AccessoryIdentity(certificateChain: chain, leafCertificate: leaf, privateKeyX963: privateKeyX963)
        do {
            try replacePrivateKey(privateKeyX963)
            try replaceData(chain, account: chainAccount)
            try replaceData(leaf, account: leafAccount)
            return try load(service: service)
        } catch {
            deleteStoredIdentity()
            throw error
        }
    }

    private static func convertPKCS8ToX963(_ pkcs8: Data) throws -> Data {
        if let key = try? P256.Signing.PrivateKey(derRepresentation: pkcs8) {
            return key.x963Representation
        }
        if let text = String(data: pkcs8, encoding: .utf8),
           let key = try? P256.Signing.PrivateKey(pemRepresentation: text) {
            return key.x963Representation
        }
        // 兼容省略了 [1] publicKey 的 67 字节精简 PKCS#8 / SEC1 ECPrivateKey（04 20 + 32 字节私钥标量 d）：
        let bytes = [UInt8](pkcs8)
        if bytes.count >= 34 {
            for offset in 0...(bytes.count - 34) {
                if bytes[offset] == 0x04 && bytes[offset + 1] == 0x20 {
                    let scalar = Data(bytes[(offset + 2)..<(offset + 34)])
                    if let key = try? P256.Signing.PrivateKey(rawRepresentation: scalar) {
                        return key.x963Representation
                    }
                }
            }
        }
        throw StoreError.invalidPrivateKey
    }

    /// 从 PKCS#7 DER (`certificate.p7b`) 中扫描并提取与 P-256 私钥公钥完全匹配的 X.509 叶子证书。
    private static func extractMatchingLeafCertificate(from p7b: Data, matchingX963 x963: Data) throws -> Data {
        guard x963.count == 97 else { throw StoreError.invalidPrivateKey }
        let expectedPublicKey = x963.prefix(65)
        let bytes = [UInt8](p7b)
        var index = 0
        while index + 4 < bytes.count {
            if bytes[index] == 0x30 {
                if let total = asn1TotalLength(bytes, at: index), total >= 128, index + total <= bytes.count {
                    let candidate = Data(bytes[index..<(index + total)])
                    if let cert = SecCertificateCreateWithData(nil, candidate as CFData),
                       let pubKey = SecCertificateCopyKey(cert),
                       let pubBytes = SecKeyCopyExternalRepresentation(pubKey, nil) as Data?,
                       pubBytes == expectedPublicKey {
                        return candidate
                    }
                }
            }
            index += 1
        }
        throw StoreError.leafExtractionFailed
    }

    private static func asn1TotalLength(_ bytes: [UInt8], at offset: Int) -> Int? {
        guard offset + 2 <= bytes.count else { return nil }
        let firstLen = Int(bytes[offset + 1])
        if firstLen < 0x80 {
            return 2 + firstLen
        }
        let countOfLenBytes = firstLen & 0x7f
        guard (1...3).contains(countOfLenBytes), offset + 2 + countOfLenBytes <= bytes.count else {
            return nil
        }
        var contentLength = 0
        for i in 0..<countOfLenBytes {
            contentLength = (contentLength << 8) | Int(bytes[offset + 2 + i])
        }
        return 2 + countOfLenBytes + contentLength
    }

    private static func stagingDirectory() throws -> URL {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw StoreError.documentsUnavailable
        }
        return documents.appendingPathComponent("IdentityImport", isDirectory: true)
    }

    private static func readBounded(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize,
              size > 0, size <= maximumIdentityFileSize else {
            throw StoreError.invalidStagingFile(url.lastPathComponent)
        }
        let data = try Data(contentsOf: url, options: [.uncached])
        guard !data.isEmpty, data.count <= maximumIdentityFileSize else {
            throw StoreError.invalidStagingFile(url.lastPathComponent)
        }
        return data
    }

    private static func replacePrivateKey(_ representation: Data) throws {
        var error: Unmanaged<CFError>?
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate,
            kSecAttrKeySizeInBits: 256
        ]
        guard let key = SecKeyCreateWithData(representation as CFData, attributes as CFDictionary, &error) else {
            if let error { throw error.takeRetainedValue() }
            throw StoreError.invalidPrivateKey
        }
        SecItemDelete(privateKeyQuery() as CFDictionary)
        var query = privateKeyQuery()
        query[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        query[kSecValueRef] = key
        try requireSuccess(SecItemAdd(query as CFDictionary, nil))
    }

    private static func readPrivateKey(service: String) throws -> SecKey {
        var query = privateKeyQuery(service: service)
        query[kSecReturnRef] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        guard status != errSecItemNotFound else { throw StoreError.identityMissing }
        try requireSuccess(status)
        guard let key = value as! SecKey? else { throw StoreError.invalidPrivateKey }
        return key
    }

    private static func replaceData(_ data: Data, account: String) throws {
        let base = dataQuery(account: account)
        SecItemDelete(base as CFDictionary)
        var query = base
        query[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        query[kSecValueData] = data
        try requireSuccess(SecItemAdd(query as CFDictionary, nil))
    }

    private static func readData(account: String, service: String) throws -> Data {
        var query = dataQuery(account: account, service: service)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        guard status != errSecItemNotFound else { throw StoreError.identityMissing }
        try requireSuccess(status)
        guard let data = value as? Data else { throw StoreError.invalidStoredIdentity }
        return data
    }

    private static func privateKeyQuery(service: String = AccessoryIdentityStore.service) -> [CFString: Any] {
        [
            kSecClass: kSecClassKey,
            kSecAttrApplicationTag: Data("\(service).private-key".utf8),
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate
        ]
    }

    private static func dataQuery(account: String, service: String = AccessoryIdentityStore.service) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
    }

    private static func requireSuccess(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw StoreError.keychain(status) }
    }

    private enum StoreError: LocalizedError {
        case documentsUnavailable
        case identityMissing
        case invalidStagingFile(String)
        case invalidPrivateKey
        case leafExtractionFailed
        case invalidStoredIdentity
        case keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .documentsUnavailable: return "App 的 Documents 目录不可用"
            case .identityMissing: return "Keychain 中未存储 MFi 身份"
            case .invalidStagingFile(let name): return "身份导入文件缺失或无效：\(name)"
            case .invalidPrivateKey: return "导入的 P-256 私钥无效"
            case .leafExtractionFailed: return "证书链中没有与私钥匹配的证书"
            case .invalidStoredIdentity: return "已存储的 MFi 身份无效"
            case .keychain(let status):
                return (SecCopyErrorMessageString(status, nil) as String?) ?? "Keychain 错误 \(status)"
            }
        }
    }
}
