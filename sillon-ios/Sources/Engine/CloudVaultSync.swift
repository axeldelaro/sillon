import CommonCrypto
import CryptoKit
import Foundation

/// MARVIN-CLOUD-VAULT-V1 compatible authenticated encryption (`marvin-etm-sha256-v1`)
/// for cross-platform profile backup & encrypted cloud sync with Windows & Android.
public enum MarvinVaultCrypto {
    public static let kdfIterations: UInt32 = 60_000

    public static func normalizePseudo(_ pseudo: String) -> String {
        pseudo.precomposedStringWithCompatibilityMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    public static func computeDTag(pseudo: String) -> String {
        let norm = normalizePseudo(pseudo)
        let digest = SHA256.hash(data: Data("MARVIN:CLOUD:V1:PSEUDO:\(norm)".utf8))
            .map { String(format: "%02x", $0) }.joined()
        return "marvin-v1-\(digest.prefix(32))"
    }

    public static func deriveKey(password: String, salt: Data, iterations: UInt32 = kdfIterations) -> Data {
        var derived = Data(count: 32)
        let pwData = Data(password.utf8)
        derived.withUnsafeMutableBytes { outPtr in
            salt.withUnsafeBytes { saltPtr in
                pwData.withUnsafeBytes { pwPtr in
                    _ = CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        pwPtr.bindMemory(to: Int8.self).baseAddress,
                        pwData.count,
                        saltPtr.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterations,
                        outPtr.bindMemory(to: UInt8.self).baseAddress,
                        32
                    )
                }
            }
        }
        return derived
    }

    public static func encryptBox(key32: Data, plaintext: Data, aad: String) -> String {
        var nonce = Data(count: 16)
        _ = nonce.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        let encKey = hmacSha256(key: key32, data: Data("MARVIN:ENC:V1:".utf8) + nonce)
        let macKey = hmacSha256(key: key32, data: Data("MARVIN:MAC:V1:".utf8) + nonce)
        let cipher = sha256CtrXor(encKey: encKey, nonce: nonce, data: plaintext)
        let aadData = Data(aad.utf8)
        var aadLen = UInt32(aadData.count).bigEndian
        let aadLenData = Data(bytes: &aadLen, count: 4)
        let tag = hmacSha256(key: macKey, data: Data("MARVIN:AUTH:V1:".utf8) + aadLenData + aadData + nonce + cipher)
        return base64UrlEncode(nonce + tag + cipher)
    }

    public static func decryptBox(key32: Data, b64: String, aad: String) -> Data? {
        guard let raw = base64UrlDecode(b64), raw.count >= 48 else { return nil }
        let nonce = raw[0..<16]
        let tag = raw[16..<48]
        let cipher = raw[48...]
        let encKey = hmacSha256(key: key32, data: Data("MARVIN:ENC:V1:".utf8) + nonce)
        let macKey = hmacSha256(key: key32, data: Data("MARVIN:MAC:V1:".utf8) + nonce)
        let aadData = Data(aad.utf8)
        var aadLen = UInt32(aadData.count).bigEndian
        let aadLenData = Data(bytes: &aadLen, count: 4)
        let expected = hmacSha256(key: macKey, data: Data("MARVIN:AUTH:V1:".utf8) + aadLenData + aadData + nonce + cipher)
        guard constantTimeEqual(Data(tag), expected) else { return nil }
        return sha256CtrXor(encKey: encKey, nonce: Data(nonce), data: Data(cipher))
    }

    private static func hmacSha256(key: Data, data: Data) -> Data {
        let sk = SymmetricKey(data: key)
        return Data(HMAC<SHA256>.authenticationCode(for: data, using: sk))
    }

    private static func sha256CtrXor(encKey: Data, nonce: Data, data: Data) -> Data {
        var out = Data(count: data.count)
        var offset = 0
        var counter: UInt32 = 0
        while offset < data.count {
            var cBE = counter.bigEndian
            let blockInput = encKey + nonce + Data(bytes: &cBE, count: 4)
            let block = Array(SHA256.hash(data: blockInput))
            let chunkLen = min(32, data.count - offset)
            for i in 0..<chunkLen {
                out[offset + i] = data[offset + i] ^ block[i]
            }
            offset += chunkLen
            counter &+= 1
        }
        return out
    }

    private static func constantTimeEqual(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count { diff |= a[i] ^ b[i] }
        return diff == 0
    }

    public static func base64UrlEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func base64UrlDecode(_ str: String) -> Data? {
        var s = str.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: s)
    }
}

/// Pulls an existing MARVIN Cloud Vault (published from Android or Windows) over public Nostr relays.
public enum CloudVaultReader {
    private static let relays = [
        "wss://nos.lol",
        "wss://nostr.mom",
        "wss://relay.snort.social",
        "wss://relay.primal.net"
    ]

    public struct SyncedLibraryPayload {
        public let playlists: [UserPlaylist]
        public let pseudo: String
    }

    public static func pullLibrary(pseudo: String, password: String) async -> SyncedLibraryPayload? {
        let dTag = MarvinVaultCrypto.computeDTag(pseudo: pseudo)
        for relay in relays {
            if let envelope = await queryRelayEvent(relayUrl: relay, dTag: dTag),
               let saltB64 = envelope["pw_salt"] as? String,
               let pwWrap = envelope["pw_wrap"] as? String,
               let libBox = envelope["lib_box"] as? String,
               let salt = MarvinVaultCrypto.base64UrlDecode(saltB64) {
                let kek = MarvinVaultCrypto.deriveKey(password: password, salt: salt)
                if let dek = MarvinVaultCrypto.decryptBox(key32: kek, b64: pwWrap, aad: "pw:\(dTag)"),
                   let libRaw = MarvinVaultCrypto.decryptBox(key32: dek, b64: libBox, aad: "lib:\(dTag)"),
                   let libJson = try? JSONSerialization.jsonObject(with: libRaw) as? [String: Any] {
                    let parsed = parsePortablePlaylists(libJson)
                    return SyncedLibraryPayload(playlists: parsed, pseudo: pseudo)
                }
            }
        }
        return nil
    }

    private static func queryRelayEvent(relayUrl: String, dTag: String) async -> [String: Any]? {
        guard let url = URL(string: relayUrl) else { return nil }
        let task = URLSession.shared.webSocketTask(with: url)
        task.resume()
        defer { task.cancel(with: .goingAway, reason: nil) }

        let subId = "mv_\(Int.random(in: 1000...9999))"
        let reqObj: [Any] = ["REQ", subId, ["kinds": [30078], "#d": [dTag], "limit": 1]]
        guard let reqData = try? JSONSerialization.data(withJSONObject: reqObj),
              let reqStr = String(data: reqData, encoding: .utf8) else { return nil }
        try? await task.send(.string(reqStr))

        for _ in 0..<6 {
            guard let msg = try? await withTimeout(seconds: 3.5, operation: { try await task.receive() }) else { break }
            if case .string(let text) = msg,
               let data = text.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: data) as? [Any],
               let kind = arr.first as? String {
                if kind == "EVENT", arr.count >= 3,
                   let ev = arr[2] as? [String: Any],
                   let content = ev["content"] as? String,
                   let cdata = content.data(using: .utf8),
                   let env = try? JSONSerialization.jsonObject(with: cdata) as? [String: Any] {
                    return env
                }
                if kind == "EOSE" { break }
            }
        }
        return nil
    }

    private static func withTimeout<T>(seconds: Double, operation: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw URLError(.timedOut)
            }
            let result = try await group.next()!
            group.cancelAll()
            return result
        }
    }

    private static func parsePortablePlaylists(_ lib: [String: Any]) -> [UserPlaylist] {
        guard let rawPls = lib["playlists"] as? [[String: Any]] else { return [] }
        return rawPls.compactMap { pl in
            let name = (pl["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let id = (pl["id"] as? String) ?? UUID().uuidString
            let isFav = (pl["builtin"] as? Bool == true) || id == "favorites"
            let rawTracks = (pl["tracks"] as? [[String: Any]]) ?? []
            let tracks: [TrackItem] = rawTracks.compactMap { t in
                let title = (t["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return nil }
                return TrackItem(
                    id: (t["id"] as? String) ?? UUID().uuidString,
                    title: title,
                    artist: (t["artist"] as? String) ?? "Artiste inconnu",
                    album: (t["album"] as? String) ?? "",
                    durationSec: t["duration"] as? Int ?? 0,
                    thumbnailUrl: (t["thumbnail"] as? String) ?? "",
                    previewUrl: (t["preview_url"] as? String) ?? "",
                    source: (t["source"] as? String) ?? "deezer"
                )
            }
            return UserPlaylist(id: id, name: name, tracks: tracks, isFavorites: isFav)
        }
    }
}
