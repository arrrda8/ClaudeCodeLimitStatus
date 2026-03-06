import Foundation
import CommonCrypto

/// Reads the sessionKey cookie directly from Chrome's cookie database
struct BrowserCookieExtractor {

    static func extractSessionKey() -> String? {
        // Try Chrome first, then Chrome profiles
        if let key = extractFromChrome() { return key }
        if let key = extractFromChromeBeta() { return key }
        return nil
    }

    // MARK: - Chrome

    private static func extractFromChrome() -> String? {
        let dbPath = NSHomeDirectory() + "/Library/Application Support/Google/Chrome/Default/Cookies"
        return extractFromChromiumDB(dbPath: dbPath, keychainService: "Chrome Safe Storage", keychainAccount: "Chrome")
    }

    private static func extractFromChromeBeta() -> String? {
        let dbPath = NSHomeDirectory() + "/Library/Application Support/Google/Chrome Beta/Default/Cookies"
        return extractFromChromiumDB(dbPath: dbPath, keychainService: "Chrome Safe Storage", keychainAccount: "Chrome")
    }

    private static func extractFromChromiumDB(dbPath: String, keychainService: String, keychainAccount: String) -> String? {
        guard FileManager.default.fileExists(atPath: dbPath) else {
            NSLog("[ClaudeMonitor] Cookie DB not found: %@", dbPath)
            return nil
        }

        // Step 1: Get encryption key from Keychain
        guard let password = getKeychainPassword(service: keychainService, account: keychainAccount) else {
            NSLog("[ClaudeMonitor] Could not get Chrome encryption key from Keychain")
            return nil
        }

        // Step 2: Read encrypted cookie value via sqlite3
        guard let encryptedHex = readCookieFromDB(dbPath: dbPath) else {
            NSLog("[ClaudeMonitor] sessionKey cookie not found in Chrome DB")
            return nil
        }

        // Step 3: Decrypt
        guard let decrypted = decryptChromeCookie(encryptedHex: encryptedHex, password: password) else {
            NSLog("[ClaudeMonitor] Failed to decrypt Chrome cookie")
            return nil
        }

        NSLog("[ClaudeMonitor] Successfully extracted sessionKey from Chrome")
        return decrypted
    }

    // MARK: - Keychain

    private static func getKeychainPassword(service: String, account: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-w", "-s", service, "-a", account]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }

    // MARK: - SQLite

    private static func readCookieFromDB(dbPath: String) -> String? {
        // Use sqlite3 CLI to avoid linking libsqlite3 directly
        // Copy the DB first since Chrome may have it locked
        let tempPath = NSTemporaryDirectory() + "claude_cookies_\(ProcessInfo.processInfo.processIdentifier).db"
        defer { try? FileManager.default.removeItem(atPath: tempPath) }

        do {
            try FileManager.default.copyItem(atPath: dbPath, toPath: tempPath)
        } catch {
            NSLog("[ClaudeMonitor] Could not copy cookie DB: %@", error.localizedDescription)
            return nil
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = [tempPath, "SELECT hex(encrypted_value) FROM cookies WHERE host_key LIKE '%claude.ai%' AND name='sessionKey' LIMIT 1;"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let hex = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (hex?.isEmpty == false) ? hex : nil
        } catch {
            return nil
        }
    }

    // MARK: - Decryption (Chrome AES-128-CBC)

    private static func decryptChromeCookie(encryptedHex: String, password: String) -> String? {
        guard let encryptedData = hexToBytes(encryptedHex) else { return nil }

        // Chrome v10 encryption: first 3 bytes are "v10" marker
        guard encryptedData.count > 3 else { return nil }
        let prefix = String(data: Data(encryptedData[0..<3]), encoding: .utf8)

        guard prefix == "v10" || prefix == "v11" else {
            NSLog("[ClaudeMonitor] Unknown Chrome cookie encryption version: %@", prefix ?? "nil")
            return nil
        }

        let ciphertext = Array(encryptedData[3...])

        // Derive key using PBKDF2
        let salt = Array("saltysalt".utf8)
        let iterations: UInt32 = 1003
        let keyLength = 16

        var derivedKey = [UInt8](repeating: 0, count: keyLength)
        let passwordBytes = Array(password.utf8)

        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2),
            passwordBytes, passwordBytes.count,
            salt, salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
            iterations,
            &derivedKey, keyLength
        )

        guard status == kCCSuccess else {
            NSLog("[ClaudeMonitor] PBKDF2 failed")
            return nil
        }

        // AES-128-CBC, IV = 16 spaces (0x20)
        let iv = [UInt8](repeating: 0x20, count: 16)

        var decryptedBytes = [UInt8](repeating: 0, count: ciphertext.count + kCCBlockSizeAES128)
        var decryptedLength = 0

        let decryptStatus = CCCrypt(
            CCOperation(kCCDecrypt),
            CCAlgorithm(kCCAlgorithmAES128),
            CCOptions(kCCOptionPKCS7Padding),
            derivedKey, keyLength,
            iv,
            ciphertext, ciphertext.count,
            &decryptedBytes, decryptedBytes.count,
            &decryptedLength
        )

        guard decryptStatus == kCCSuccess else {
            NSLog("[ClaudeMonitor] AES decryption failed: %d", decryptStatus)
            return nil
        }

        return String(bytes: decryptedBytes[0..<decryptedLength], encoding: .utf8)
    }

    // MARK: - Helpers

    private static func hexToBytes(_ hex: String) -> [UInt8]? {
        let cleanHex = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanHex.count % 2 == 0 else { return nil }

        var bytes = [UInt8]()
        var index = cleanHex.startIndex
        while index < cleanHex.endIndex {
            let nextIndex = cleanHex.index(index, offsetBy: 2)
            let byteString = String(cleanHex[index..<nextIndex])
            guard let byte = UInt8(byteString, radix: 16) else { return nil }
            bytes.append(byte)
            index = nextIndex
        }
        return bytes
    }
}
