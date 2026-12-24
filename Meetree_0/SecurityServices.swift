import Combine
import CryptoKit
import Foundation
import LocalAuthentication
import Security

#if PAID_APPLE_DEV
import DeviceCheck
#endif

// -------------------------------------------------------------
// Keychain Helper (Per-install auth tokens)
// -------------------------------------------------------------
enum KeychainService {
    private static let service = "com.ashishkumarsharma.meetree.auth"

    static func save(_ value: String, account: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// -------------------------------------------------------------
// Device Identity & Attestation Service
// Free personal team uses per-install signed token in Keychain.
// Paid team can enable PAID_APPLE_DEV for App Attest.
// -------------------------------------------------------------
@MainActor
final class DeviceAuthService: ObservableObject {
    static let shared = DeviceAuthService()

    private let deviceIdKey = "ease_device_id"
    private let deviceTokenKey = "ease_device_token"

    @Published private(set) var deviceId: String?
    @Published private(set) var deviceToken: String?

    private init() {
        deviceId = KeychainService.load(account: deviceIdKey)
        deviceToken = KeychainService.load(account: deviceTokenKey)
    }

    var attestationMode: String {
        #if PAID_APPLE_DEV
        if DCAppAttestService.shared.isSupported {
            return "app_attest"
        }
        #endif
        return "keychain_hmac"
    }

    func saveCredentials(deviceId: String, token: String) {
        self.deviceId = deviceId
        self.deviceToken = token
        KeychainService.save(deviceId, account: deviceIdKey)
        KeychainService.save(token, account: deviceTokenKey)
    }

    func clearCredentials() {
        deviceId = nil
        deviceToken = nil
        KeychainService.delete(account: deviceIdKey)
        KeychainService.delete(account: deviceTokenKey)
    }
}

// -------------------------------------------------------------
// On-Device Data Protection & iCloud Backup Exclusion
// -------------------------------------------------------------
enum DataProtectionService {
    static func audioDirectoryURL() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("EaseAudio", isDirectory: true)
        ensureProtectedDirectory(dir, excludeFromBackup: true)
        return dir
    }

    static func attachmentsDirectoryURL() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("EaseAttachments", isDirectory: true)
        ensureProtectedDirectory(dir, excludeFromBackup: false)
        return dir
    }

    static func storeDirectoryURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = appSupport.appendingPathComponent("EaseStore", isDirectory: true)
        ensureProtectedDirectory(dir, excludeFromBackup: false)
        return dir
    }

    static func ensureProtectedDirectory(_ dir: URL, excludeFromBackup: Bool) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try? fm.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: dir.path
        )
        if excludeFromBackup {
            var mutable = dir
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? mutable.setResourceValues(values)
        }
    }

    static func protectFile(_ fileURL: URL, excludeFromBackup: Bool) {
        let fm = FileManager.default
        try? fm.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: fileURL.path
        )
        if excludeFromBackup {
            var mutable = fileURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? mutable.setResourceValues(values)
        }
    }
}

// -------------------------------------------------------------
// Optional Face ID / Device Passcode App Lock
// -------------------------------------------------------------
@MainActor
final class AppLockService: ObservableObject {
    static let shared = AppLockService()

    @Published var isLocked: Bool = false
    @Published var lastAuthError: String?

    private init() {
        isLocked = AppSettings.appLockEnabled
    }

    func lockIfEnabled() {
        if AppSettings.appLockEnabled {
            isLocked = true
        }
    }

    func unlock() async {
        guard AppSettings.appLockEnabled else {
            isLocked = false
            return
        }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            lastAuthError = error?.localizedDescription ?? "Device authentication unavailable."
            return
        }
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Unlock your Meetree meetings"
            )
            if success {
                isLocked = false
                lastAuthError = nil
            }
        } catch {
            lastAuthError = error.localizedDescription
        }
    }
}

// -------------------------------------------------------------
// E2EE Share-Link Crypto (AES-256-GCM; #key never sent to server)
// -------------------------------------------------------------
struct EncryptedSharePayload {
    let ciphertextBase64Url: String
    let nonceBase64Url: String
    let keyBase64Url: String
}

enum ShareCryptoService {
    static func encryptJSON<T: Encodable>(_ value: T) throws -> EncryptedSharePayload {
        let encoder = JSONEncoder()
        let plaintext = try encoder.encode(value)
        return try encryptData(plaintext)
    }

    static func encryptData(_ plaintext: Data) throws -> EncryptedSharePayload {
        let key = SymmetricKey(size: .bits256)
        let nonce = AES.GCM.Nonce()
        let sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce)
        let combinedCipherTag = sealed.ciphertext + sealed.tag

        let keyData = key.withUnsafeBytes { Data($0) }
        let nonceData = Data(nonce)

        return EncryptedSharePayload(
            ciphertextBase64Url: base64UrlEncode(combinedCipherTag),
            nonceBase64Url: base64UrlEncode(nonceData),
            keyBase64Url: base64UrlEncode(keyData)
        )
    }

    static func decryptData(ciphertextBase64Url: String, nonceBase64Url: String, keyBase64Url: String) throws -> Data {
        guard let cipherAndTag = base64UrlDecode(ciphertextBase64Url),
              let nonceData = base64UrlDecode(nonceBase64Url),
              let keyData = base64UrlDecode(keyBase64Url),
              cipherAndTag.count >= 16 else {
            throw NSError(domain: "EASE.Crypto", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid encrypted share payload."])
        }
        let tagLength = 16
        let ciphertext = cipherAndTag.prefix(cipherAndTag.count - tagLength)
        let tag = cipherAndTag.suffix(tagLength)
        let key = SymmetricKey(data: keyData)
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
        return try AES.GCM.open(box, using: key)
    }

    static func base64UrlEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func base64UrlDecode(_ str: String) -> Data? {
        var s = str.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem > 0 {
            s += String(repeating: "=", count: 4 - rem)
        }
        return Data(base64Encoded: s)
    }
}
