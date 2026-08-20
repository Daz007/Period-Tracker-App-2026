import Foundation
import CryptoKit

/// End-to-end encryption for the partner link.
///
/// The design goal: **CloudKit stores ciphertext only.** Apple's servers, our
/// future selves reading a database dump, and anyone who compromises the
/// container all see an opaque blob. The key exists on exactly two devices.
///
/// Pairing flow
/// 1. Tracker generates a long-term `linkKey` (32 random bytes) and a one-time
///    `inviteSecret` (16 random bytes, ~128 bits).
/// 2. From `inviteSecret` we derive, via HKDF, (a) the invite record's name and
///    (b) a wrapping key. The tracker uploads `seal(linkKey, wrapKey)`.
/// 3. The invite secret travels out of band — QR code on screen, or 26 typed
///    characters. It is never uploaded, so possession of it (and only it)
///    unwraps the link key.
/// 4. The partner derives the same record name, fetches, unwraps, stores
///    `linkKey` in the Keychain. The tracker deletes the invite record.
/// 5. Every subsequent payload is sealed with `linkKey` before it touches the
///    network.
enum PairingCrypto {

    static let inviteLifetime: TimeInterval = 10 * 60   // one-time, 10 minutes
    private static let keychainAccountPrefix = "link-key."

    // MARK: - Key material

    static func generateLinkKey() -> SymmetricKey { SymmetricKey(size: .bits256) }

    static func generateInviteSecret() -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }

    /// Deterministic CloudKit record name for an invite. Derived, not random,
    /// so the partner can find the record knowing only the typed code.
    static func inviteRecordName(from secret: Data) -> String {
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: secret),
            info: Data("periodtracker.invite.record".utf8),
            outputByteCount: 16
        )
        return "INV" + Base32.encode(derived.rawData)
    }

    static func wrappingKey(from secret: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: secret),
            info: Data("periodtracker.invite.wrap".utf8),
            outputByteCount: 32
        )
    }

    // MARK: - Sealing

    static func seal(_ payload: Data, with key: SymmetricKey) throws -> Data {
        try AES.GCM.seal(payload, using: key).combined ?? Data()
    }

    static func open(_ sealed: Data, with key: SymmetricKey) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key)
    }

    static func seal<T: Encodable>(_ value: T, with key: SymmetricKey) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try seal(encoder.encode(value), with: key)
    }

    static func open<T: Decodable>(_ type: T.Type, from sealed: Data, with key: SymmetricKey) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: open(sealed, with: key))
    }

    // MARK: - Key storage

    static func storeLinkKey(_ key: SymmetricKey, linkID: String) throws {
        try Keychain.set(key.rawData, for: keychainAccountPrefix + linkID)
    }

    static func linkKey(for linkID: String) -> SymmetricKey? {
        Keychain.data(for: keychainAccountPrefix + linkID).map(SymmetricKey.init(data:))
    }

    /// Unlinking destroys the key locally. Any ciphertext still sitting in
    /// CloudKit becomes permanently undecryptable on this device.
    static func destroyLinkKey(linkID: String) {
        Keychain.remove(keychainAccountPrefix + linkID)
    }

    // MARK: - Human-facing invite code

    /// 26 characters, grouped for typing: `A1B2C-D3E4F-...`
    static func humanReadableCode(from secret: Data) -> String {
        Base32.encode(secret).chunked(by: 5).joined(separator: "-")
    }

    static func secret(fromHumanReadableCode code: String) -> Data? {
        let cleaned = code.uppercased().filter { $0.isLetter || $0.isNumber }
        guard let data = Base32.decode(cleaned), data.count == 16 else { return nil }
        return data
    }

    /// Payload embedded in the QR code. A custom scheme so a scan from the
    /// Camera app deep-links straight into pairing.
    static func pairingURL(secret: Data, linkID: String) -> URL? {
        var components = URLComponents()
        components.scheme = "cyclelink"
        components.host = "pair"
        components.queryItems = [
            URLQueryItem(name: "c", value: Base32.encode(secret)),
            URLQueryItem(name: "l", value: linkID)
        ]
        return components.url
    }

    static func parsePairingURL(_ url: URL) -> (secret: Data, linkID: String)? {
        guard url.scheme == "cyclelink", url.host == "pair",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let code = items.first(where: { $0.name == "c" })?.value,
              let linkID = items.first(where: { $0.name == "l" })?.value,
              let secret = Base32.decode(code), secret.count == 16
        else { return nil }
        return (secret, linkID)
    }
}

extension SymmetricKey {
    var rawData: Data { withUnsafeBytes { Data($0) } }
}

/// RFC 4648 base32 without padding — unambiguous when read aloud or typed,
/// and QR encoders pack uppercase alphanumerics efficiently.
enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")

    static func encode(_ data: Data) -> String {
        var output = ""
        var buffer = 0
        var bitsLeft = 0
        for byte in data {
            buffer = (buffer << 8) | Int(byte)
            bitsLeft += 8
            while bitsLeft >= 5 {
                output.append(alphabet[(buffer >> (bitsLeft - 5)) & 31])
                bitsLeft -= 5
            }
        }
        if bitsLeft > 0 {
            output.append(alphabet[(buffer << (5 - bitsLeft)) & 31])
        }
        return output
    }

    static func decode(_ string: String) -> Data? {
        var buffer = 0
        var bitsLeft = 0
        var bytes: [UInt8] = []
        for character in string.uppercased() {
            guard let index = alphabet.firstIndex(of: character) else { return nil }
            buffer = (buffer << 5) | index
            bitsLeft += 5
            if bitsLeft >= 8 {
                bytes.append(UInt8((buffer >> (bitsLeft - 8)) & 0xFF))
                bitsLeft -= 8
            }
        }
        return Data(bytes)
    }
}

extension String {
    func chunked(by size: Int) -> [String] {
        stride(from: 0, to: count, by: size).map { offset in
            let start = index(startIndex, offsetBy: offset)
            let end = index(start, offsetBy: Swift.min(size, count - offset))
            return String(self[start..<end])
        }
    }
}
