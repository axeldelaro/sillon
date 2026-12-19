import CommonCrypto
import CryptoKit
import Foundation

// MARK: - Pure-Swift 256-Bit Unsigned Arithmetic & BIP-340 Schnorr Signatures over secp256k1
public struct UInt256: Equatable, Comparable {
    public var w0: UInt64 // least significant
    public var w1: UInt64
    public var w2: UInt64
    public var w3: UInt64 // most significant

    public static let zero = UInt256(0, 0, 0, 0)
    public static let one  = UInt256(1, 0, 0, 0)

    public init(_ w0: UInt64, _ w1: UInt64, _ w2: UInt64, _ w3: UInt64) {
        self.w0 = w0; self.w1 = w1; self.w2 = w2; self.w3 = w3
    }

    public init(bigEndianBytes data: Data) {
        let padded = data.count >= 32 ? Array(data.suffix(32)) : (Array(repeating: UInt8(0), count: 32 - data.count) + Array(data))
        func u64(_ i: Int) -> UInt64 {
            (UInt64(padded[i]) << 56) | (UInt64(padded[i+1]) << 48) | (UInt64(padded[i+2]) << 40) | (UInt64(padded[i+3]) << 32) |
            (UInt64(padded[i+4]) << 24) | (UInt64(padded[i+5]) << 16) | (UInt64(padded[i+6]) << 8) | UInt64(padded[i+7])
        }
        self.w3 = u64(0); self.w2 = u64(8); self.w1 = u64(16); self.w0 = u64(24)
    }

    public var bigEndianData: Data {
        var out = Data(count: 32)
        let words = [w3, w2, w1, w0]
        for (wi, w) in words.enumerated() {
            for b in 0..<8 {
                out[wi * 8 + b] = UInt8((w >> ((7 - b) * 8)) & 0xFF)
            }
        }
        return out
    }

    public var isZero: Bool { (w0 | w1 | w2 | w3) == 0 }
    public var isEven: Bool { (w0 & 1) == 0 }

    public func bit(at index: Int) -> Bool {
        let wi = index / 64
        let bi = index % 64
        let word: UInt64 = wi == 0 ? w0 : (wi == 1 ? w1 : (wi == 2 ? w2 : w3))
        return ((word >> bi) & 1) == 1
    }

    public static func < (lhs: UInt256, rhs: UInt256) -> Bool {
        if lhs.w3 != rhs.w3 { return lhs.w3 < rhs.w3 }
        if lhs.w2 != rhs.w2 { return lhs.w2 < rhs.w2 }
        if lhs.w1 != rhs.w1 { return lhs.w1 < rhs.w1 }
        return lhs.w0 < rhs.w0
    }

    public static func addWithCarry(_ a: UInt256, _ b: UInt256) -> (UInt256, Bool) {
        let (r0, c0) = a.w0.addingReportingOverflow(b.w0)
        let (s1, c1a) = a.w1.addingReportingOverflow(b.w1)
        let (r1, c1b) = s1.addingReportingOverflow(c0 ? 1 : 0)
        let c1 = c1a || c1b
        let (s2, c2a) = a.w2.addingReportingOverflow(b.w2)
        let (r2, c2b) = s2.addingReportingOverflow(c1 ? 1 : 0)
        let c2 = c2a || c2b
        let (s3, c3a) = a.w3.addingReportingOverflow(b.w3)
        let (r3, c3b) = s3.addingReportingOverflow(c2 ? 1 : 0)
        return (UInt256(r0, r1, r2, r3), c3a || c3b)
    }

    public static func subWithBorrow(_ a: UInt256, _ b: UInt256) -> (UInt256, Bool) {
        let (r0, b0) = a.w0.subtractingReportingOverflow(b.w0)
        let (s1, b1a) = a.w1.subtractingReportingOverflow(b.w1)
        let (r1, b1b) = s1.subtractingReportingOverflow(b0 ? 1 : 0)
        let b1 = b1a || b1b
        let (s2, b2a) = a.w2.subtractingReportingOverflow(b.w2)
        let (r2, b2b) = s2.subtractingReportingOverflow(b1 ? 1 : 0)
        let b2 = b2a || b2b
        let (s3, b3a) = a.w3.subtractingReportingOverflow(b.w3)
        let (r3, b3b) = s3.subtractingReportingOverflow(b2 ? 1 : 0)
        return (UInt256(r0, r1, r2, r3), b3a || b3b)
    }

    public static func addMod(_ a: UInt256, _ b: UInt256, mod m: UInt256) -> UInt256 {
        let (sum, carry) = addWithCarry(a, b)
        if carry || sum >= m { return subWithBorrow(sum, m).0 }
        return sum
    }

    public static func subMod(_ a: UInt256, _ b: UInt256, mod m: UInt256) -> UInt256 {
        let (diff, borrow) = subWithBorrow(a, b)
        if borrow { return addWithCarry(diff, m).0 }
        return diff
    }

    public static func mulMod(_ a: UInt256, _ b: UInt256, mod m: UInt256) -> UInt256 {
        var res = UInt256.zero
        var addend = a >= m ? subWithBorrow(a, m).0 : a
        for i in 0..<256 {
            if b.bit(at: i) {
                res = addMod(res, addend, mod: m)
            }
            addend = addMod(addend, addend, mod: m)
        }
        return res
    }

    public static func powMod(_ base: UInt256, _ exp: UInt256, mod m: UInt256) -> UInt256 {
        var res = UInt256.one
        var b = base >= m ? subWithBorrow(base, m).0 : base
        for i in 0..<256 {
            if exp.bit(at: i) {
                res = mulMod(res, b, mod: m)
            }
            b = mulMod(b, b, mod: m)
        }
        return res
    }

    public static func reduce(_ a: UInt256, mod m: UInt256) -> UInt256 {
        var x = a
        while x >= m { x = subWithBorrow(x, m).0 }
        return x
    }
}

public enum Secp256k1Schnorr {
    public static let P = UInt256(0xFFFFFFFEFFFFFC2F, 0xFFFFFFFFFFFFFFFF, 0xFFFFFFFFFFFFFFFF, 0xFFFFFFFFFFFFFFFF)
    public static let N = UInt256(0xBFD25E8CD0364141, 0xBAAEDCE6AF48A03B, 0xFFFFFFFFFFFFFFFE, 0xFFFFFFFFFFFFFFFF)
    public static let PMinus2 = UInt256(0xFFFFFFFEFFFFFC2D, 0xFFFFFFFFFFFFFFFF, 0xFFFFFFFFFFFFFFFF, 0xFFFFFFFFFFFFFFFF)
    public static let Gx = UInt256(0x59F2815B16F81798, 0x029BFCDB2DCE28D9, 0x55A06295CE870B07, 0x79BE667EF9DCBBAC)
    public static let Gy = UInt256(0x9C47D08FFB10D4B8, 0xFD17B448A6855419, 0x5DA4FBFC0E1108A8, 0x483ADA7726A3C465)

    public struct Point: Equatable {
        public let x: UInt256
        public let y: UInt256
    }

    private static func invP(_ a: UInt256) -> UInt256 {
        UInt256.powMod(a, PMinus2, mod: P)
    }

    public static func pointAdd(_ p1: Point?, _ p2: Point?) -> Point? {
        guard let a = p1 else { return p2 }
        guard let b = p2 else { return p1 }
        let lam: UInt256
        if a.x == b.x {
            if a.y != b.y { return nil }
            let x2 = UInt256.mulMod(a.x, a.x, mod: P)
            let num = UInt256.addMod(UInt256.addMod(x2, x2, mod: P), x2, mod: P)
            let den = UInt256.addMod(a.y, a.y, mod: P)
            lam = UInt256.mulMod(num, invP(den), mod: P)
        } else {
            let num = UInt256.subMod(b.y, a.y, mod: P)
            let den = UInt256.subMod(b.x, a.x, mod: P)
            lam = UInt256.mulMod(num, invP(den), mod: P)
        }
        let l2 = UInt256.mulMod(lam, lam, mod: P)
        let x3 = UInt256.subMod(UInt256.subMod(l2, a.x, mod: P), b.x, mod: P)
        let y3 = UInt256.subMod(UInt256.mulMod(lam, UInt256.subMod(a.x, x3, mod: P), mod: P), a.y, mod: P)
        return Point(x: x3, y: y3)
    }

    public static func pointMul(_ pt: Point, _ scalar: UInt256) -> Point? {
        let k = UInt256.reduce(scalar, mod: N)
        guard !k.isZero else { return nil }
        var result: Point? = nil
        var addend: Point? = pt
        for i in 0..<256 {
            if k.bit(at: i) { result = pointAdd(result, addend) }
            addend = pointAdd(addend, addend)
        }
        return result
    }

    public static func generatePrivateKey() -> Data {
        while true {
            var bytes = Data(count: 32)
            _ = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
            let v = UInt256(bigEndianBytes: bytes)
            if !v.isZero && v < N { return bytes }
        }
    }

    public static func pubkeyHex(privKey32: Data) -> String {
        let d = UInt256(bigEndianBytes: privKey32)
        guard let pt = pointMul(Point(x: Gx, y: Gy), d) else { return "" }
        return pt.x.bigEndianData.map { String(format: "%02x", $0) }.joined()
    }

    private static func taggedHash(tag: String, msg: Data) -> Data {
        let th = Data(SHA256.hash(data: Data(tag.utf8)))
        return Data(SHA256.hash(data: th + th + msg))
    }

    public static func signHex(msg32: Data, privKey32: Data, auxRand32: Data? = nil) -> String? {
        let d0 = UInt256(bigEndianBytes: privKey32)
        guard !d0.isZero && d0 < N else { return nil }
        let G = Point(x: Gx, y: Gy)
        guard let Ppt = pointMul(G, d0) else { return nil }
        let d = Ppt.y.isEven ? d0 : UInt256.subWithBorrow(N, d0).0

        var aux = auxRand32 ?? Data(count: 32)
        if auxRand32 == nil {
            _ = aux.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
        }
        let dBytes = d.bigEndianData
        let hAux = Array(taggedHash(tag: "BIP0340/aux", msg: aux))
        var t = Data(count: 32)
        for i in 0..<32 { t[i] = dBytes[i] ^ hAux[i] }

        let pxBytes = Ppt.x.bigEndianData
        let rand = taggedHash(tag: "BIP0340/nonce", msg: t + pxBytes + msg32)
        let k0 = UInt256.reduce(UInt256(bigEndianBytes: rand), mod: N)
        guard !k0.isZero, let Rpt = pointMul(G, k0) else { return nil }
        let k = Rpt.y.isEven ? k0 : UInt256.subWithBorrow(N, k0).0

        let rxBytes = Rpt.x.bigEndianData
        let eHash = taggedHash(tag: "BIP0340/challenge", msg: rxBytes + pxBytes + msg32)
        let e = UInt256.reduce(UInt256(bigEndianBytes: eHash), mod: N)
        let s = UInt256.addMod(k, UInt256.mulMod(e, d, mod: N), mod: N)
        let sig = rxBytes + s.bigEndianData
        return sig.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - MARVIN-CLOUD-VAULT-V1 Authenticated Box Crypto (Bit-for-Bit Identical to Android & Windows)
public enum MarvinVaultCrypto {
    public static let kdfIterations: UInt32 = 60_000

    public static func normalizePseudo(_ pseudo: String) -> String {
        pseudo.precomposedStringWithCompatibilityMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    public static func normalizeRecoveryCode(_ code: String) -> String {
        code.uppercased().filter { ($0 >= "A" && $0 <= "Z") || ($0 >= "0" && $0 <= "9") }
    }

    public static func computeDTag(pseudo: String) -> String {
        let norm = normalizePseudo(pseudo)
        let digest = SHA256.hash(data: Data("MARVIN:CLOUD:V1:PSEUDO:\(norm)".utf8))
            .map { String(format: "%02x", $0) }.joined()
        return "marvin-v1-\(digest.prefix(32))"
    }

    public static func generateRecoveryCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let groups = (0..<4).map { _ in String((0..<4).map { _ in alphabet.randomElement()! }) }
        return groups.joined(separator: "-")
    }

    public static func randomBytes(_ count: Int) -> Data {
        var data = Data(count: count)
        _ = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!) }
        return data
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
        let nonce = randomBytes(16)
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

public struct CloudSessionCredentials: Codable {
    public var pseudo: String
    public var dTag: String
    public var privKeyHex: String
    public var dekB64: String
    public var pwSaltB64: String
    public var pwWrap: String
    public var recSaltB64: String
    public var recWrap: String
    public var rev: Int
}

/// Full Bidirectional Cloud Account Vault (Create, Login, Pull, Push) interoperable with Android & Windows!
public enum CloudVaultSync {
    private static let relays = [
        "wss://nos.lol",
        "wss://nostr.mom",
        "wss://relay.snort.social",
        "wss://relay.primal.net",
        "wss://offchain.pub"
    ]

    public struct SyncedLibraryPayload {
        public let playlists: [UserPlaylist]
        public let session: CloudSessionCredentials
    }

    public static func createAccount(pseudo: String, password: String, playlists: [UserPlaylist]) async -> (session: CloudSessionCredentials, recoveryCode: String)? {
        let dTag = MarvinVaultCrypto.computeDTag(pseudo: pseudo)
        let privKey = Secp256k1Schnorr.generatePrivateKey()
        let dek = MarvinVaultCrypto.randomBytes(32)
        let pwSalt = MarvinVaultCrypto.randomBytes(16)
        let recSalt = MarvinVaultCrypto.randomBytes(16)
        let recoveryCode = MarvinVaultCrypto.generateRecoveryCode()

        let pwKek = MarvinVaultCrypto.deriveKey(password: password, salt: pwSalt)
        let recKek = MarvinVaultCrypto.deriveKey(password: MarvinVaultCrypto.normalizeRecoveryCode(recoveryCode), salt: recSalt)
        let pwWrap = MarvinVaultCrypto.encryptBox(key32: pwKek, plaintext: dek, aad: "pw:\(dTag)")
        let recWrap = MarvinVaultCrypto.encryptBox(key32: recKek, plaintext: dek, aad: "rec:\(dTag)")

        let creds = CloudSessionCredentials(
            pseudo: pseudo.trimmingCharacters(in: .whitespacesAndNewlines),
            dTag: dTag,
            privKeyHex: privKey.map { String(format: "%02x", $0) }.joined(),
            dekB64: MarvinVaultCrypto.base64UrlEncode(dek),
            pwSaltB64: MarvinVaultCrypto.base64UrlEncode(pwSalt),
            pwWrap: pwWrap,
            recSaltB64: MarvinVaultCrypto.base64UrlEncode(recSalt),
            recWrap: recWrap,
            rev: 1
        )
        let pushed = await pushLibrary(session: creds, playlists: playlists)
        return pushed ? (creds, recoveryCode) : nil
    }

    public static func loginAndPull(pseudo: String, password: String) async -> SyncedLibraryPayload? {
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
                    let privKeyHex: String
                    if let keyBox = envelope["key_box"] as? String,
                       let privBytes = MarvinVaultCrypto.decryptBox(key32: dek, b64: keyBox, aad: "key:\(dTag)") {
                        privKeyHex = privBytes.map { String(format: "%02x", $0) }.joined()
                    } else {
                        privKeyHex = Secp256k1Schnorr.generatePrivateKey().map { String(format: "%02x", $0) }.joined()
                    }
                    let creds = CloudSessionCredentials(
                        pseudo: pseudo.trimmingCharacters(in: .whitespacesAndNewlines),
                        dTag: dTag,
                        privKeyHex: privKeyHex,
                        dekB64: MarvinVaultCrypto.base64UrlEncode(dek),
                        pwSaltB64: saltB64,
                        pwWrap: pwWrap,
                        recSaltB64: (envelope["rec_salt"] as? String) ?? "",
                        recWrap: (envelope["rec_wrap"] as? String) ?? "",
                        rev: (envelope["rev"] as? Int) ?? 1
                    )
                    return SyncedLibraryPayload(playlists: parsePortablePlaylists(libJson), session: creds)
                }
            }
        }
        return nil
    }

    public static func pushLibrary(session: CloudSessionCredentials, playlists: [UserPlaylist]) async -> Bool {
        guard let dek = MarvinVaultCrypto.base64UrlDecode(session.dekB64),
              let privKey = hexToData(session.privKeyHex), privKey.count == 32 else { return false }

        let libDict: [String: Any] = [
            "playlists": playlists.map { pl -> [String: Any] in
                [
                    "id": pl.id,
                    "name": pl.name,
                    "builtin": pl.isFavorites,
                    "tracks": pl.tracks.prefix(150).map { t -> [String: Any] in
                        [
                            "id": t.id, "title": t.title, "artist": t.artist, "album": t.album,
                            "duration": t.durationSec, "thumbnail": t.thumbnailUrl,
                            "preview_url": t.previewUrl, "source": t.source
                        ]
                    }
                ]
            }
        ]
        guard let libRaw = try? JSONSerialization.data(withJSONObject: libDict) else { return false }
        let libBox = MarvinVaultCrypto.encryptBox(key32: dek, plaintext: libRaw, aad: "lib:\(session.dTag)")
        let keyBox = MarvinVaultCrypto.encryptBox(key32: dek, plaintext: privKey, aad: "key:\(session.dTag)")
        let now = Int(Date().timeIntervalSince1970)
        let env: [String: Any] = [
            "v": 1,
            "alg": "marvin-etm-sha256-v1",
            "d": session.dTag,
            "rev": session.rev,
            "updated_at": now,
            "pw_salt": session.pwSaltB64,
            "pw_wrap": session.pwWrap,
            "rec_salt": session.recSaltB64,
            "rec_wrap": session.recWrap,
            "key_box": keyBox,
            "lib_box": libBox
        ]
        guard let contentData = try? JSONSerialization.data(withJSONObject: env),
              let contentStr = String(data: contentData, encoding: .utf8) else { return false }

        let pubkey = Secp256k1Schnorr.pubkeyHex(privKey32: privKey)
        let tags: [[String]] = [["d", session.dTag], ["app", "marvin"]]
        let serArr: [Any] = [0, pubkey, now, 30078, tags, contentStr]
        guard let serData = try? JSONSerialization.data(withJSONObject: serArr, options: [.withoutEscapingSlashes]) else { return false }
        let idBytes = Data(SHA256.hash(data: serData))
        let idHex = idBytes.map { String(format: "%02x", $0) }.joined()
        guard let sigHex = Secp256k1Schnorr.signHex(msg32: idBytes, privKey32: privKey) else { return false }

        let eventObj: [String: Any] = [
            "id": idHex, "pubkey": pubkey, "created_at": now,
            "kind": 30078, "tags": tags, "content": contentStr, "sig": sigHex
        ]
        let frame: [Any] = ["EVENT", eventObj]
        guard let frameData = try? JSONSerialization.data(withJSONObject: frame),
              let frameStr = String(data: frameData, encoding: .utf8) else { return false }

        var okCount = 0
        for relay in relays.prefix(4) {
            if await publishToRelay(relayUrl: relay, eventFrame: frameStr) { okCount += 1 }
            if okCount >= 2 { return true }
        }
        return okCount >= 1
    }

    private static func publishToRelay(relayUrl: String, eventFrame: String) async -> Bool {
        guard let url = URL(string: relayUrl) else { return false }
        let task = URLSession.shared.webSocketTask(with: url)
        task.resume()
        defer { task.cancel(with: .goingAway, reason: nil) }
        do {
            try await task.send(.string(eventFrame))
            let msg = try await withTimeout(seconds: 3.5) { try await task.receive() }
            if case .string(let txt) = msg, txt.contains("\"OK\"") && txt.contains("true") {
                return true
            }
        } catch {}
        return false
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

    private static func hexToData(_ hex: String) -> Data? {
        let chars = Array(hex)
        guard chars.count % 2 == 0 else { return nil }
        var out = Data(capacity: chars.count / 2)
        var i = 0
        while i < chars.count {
            guard let byte = UInt8(String(chars[i...i+1]), radix: 16) else { return nil }
            out.append(byte)
            i += 2
        }
        return out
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
