import XCTest
@testable import Marvin

final class MarvinCoreTests: XCTestCase {
    func testAll22StudioThemes() {
        XCTAssertEqual(MarvinTheme.allCases.count, 22)
        let darkCount = MarvinTheme.allCases.filter(\.isDark).count
        let lightCount = MarvinTheme.allCases.filter { !$0.isDark }.count
        XCTAssertEqual(darkCount, 15)
        XCTAssertEqual(lightCount, 7)
    }

    func testBleJamBeaconAndFramerInterop() {
        let encoded = BleJamProtocol.encodeBeacon(shortCode: "AB9-4K2", hostName: "Axel iPhone")
        XCTAssertLessThanOrEqual(encoded.count, 20)
        let decoded = BleJamProtocol.decodeBeacon(encoded)
        XCTAssertEqual(decoded?.shortCode, "AB9-4K2")
        XCTAssertEqual(decoded?.hostName, "Axel iPhone")

        let payload = Data(String(repeating: "marvin-jam-", count: 40).utf8)
        let chunks = BleJamFramer.chunkMessage(msgId: 1337, payload: payload, maxChunkSize: 20)
        XCTAssertGreaterThan(chunks.count, 5)
        let reassembler = BleJamFramer.FrameReassembler()
        var output: Data? = nil
        for c in chunks { output = reassembler.feed(peerKey: "android-peer", frame: c) }
        XCTAssertEqual(output, payload)
    }

    func testAutoMixAndContentFilter() {
        let direct = AutoMixEngine.computePlan(outgoingBpm: 120, incomingBpm: 123, outgoingDurationMs: 210_000, incomingDurationMs: 210_000, baseCrossfadeSec: 4)
        XCTAssertNotNil(direct)
        XCTAssertTrue(direct?.tempoMatched ?? false)

        let explicitSong = TrackItem(id: "1", title: "Raw", artist: "A", explicit: true)
        let radio = TrackItem(id: "radio_fip", title: "FIP", artist: "Live", source: "radio", explicit: true)
        XCTAssertTrue(ContentFilterPolicy.isBlockedByExplicitFilter(explicitSong, hideExplicit: true))
        XCTAssertFalse(ContentFilterPolicy.isBlockedByExplicitFilter(radio, hideExplicit: true))
    }

    func testBlindTestAndRssParser() {
        let pool = (1...6).map { TrackItem(id: "t\($0)", title: "Song \($0)", artist: "Artist \($0)") }
        let rounds = BlindTestEngine.buildRounds(pool: pool, roundCount: 5)
        XCTAssertEqual(rounds.count, 5)
        XCTAssertEqual(BlindTestEngine.computePoints(correct: true, elapsedMs: 0, streakBefore: 5), 250)

        let rss = """
        <rss><channel><item>
          <title>Épisode Test</title>
          <enclosure url="https://example.com/ep1.mp3" type="audio/mpeg"/>
          <itunes:duration>12:30</itunes:duration>
        </item></channel></rss>
        """
        let eps = RadioPodcastEngine.parseRssXml(data: Data(rss.utf8), showId: "s1", showTitle: "Show")
        XCTAssertEqual(eps.count, 1)
        XCTAssertEqual(eps[0].durationSec, 750)
    }

    func testVaultCryptoAndBip340Schnorr() {
        let key = MarvinVaultCrypto.deriveKey(password: "secret123", salt: Data("0123456789abcdef".utf8), iterations: 1_000)
        let box = MarvinVaultCrypto.encryptBox(key32: key, plaintext: Data("bonjour marvin".utf8), aad: "lib:test")
        let plain = MarvinVaultCrypto.decryptBox(key32: key, b64: box, aad: "lib:test")
        XCTAssertEqual(plain, Data("bonjour marvin".utf8))
        XCTAssertNil(MarvinVaultCrypto.decryptBox(key32: key, b64: box, aad: "wrong"))

        // BIP-340 Test Vector #0 (privkey = 0x00..03 -> known x-only pubkey)
        var priv = Data(repeating: 0, count: 32)
        priv[31] = 3
        let pub = Secp256k1Schnorr.pubkeyHex(privKey32: priv)
        XCTAssertEqual(pub, "f9308a019258c31049344f85f89d5229b531c845836f99b08601f113bce036f9")
        let msg = Data(repeating: 0, count: 32)
        let aux = Data(repeating: 0, count: 32)
        let sig = Secp256k1Schnorr.signHex(msg32: msg, privKey32: priv, auxRand32: aux)
        XCTAssertEqual(sig?.count, 128)
        XCTAssertEqual(sig, "e907831f80848d1069a5371b402410364bdf1c5f8307b0084c55f1ce2dca821525f66a4a85ea8b71e482a74f382d2ce5ebeee8fdb2172f477df4900d310536c0")
    }

    func testEq10BandsAndWifiQrCode() {
        XCTAssertEqual(EqPreset.allCases.count, 9)
        XCTAssertEqual(EqPreset.freqHz.count, 10)
        for preset in EqPreset.allCases {
            XCTAssertEqual(preset.bandsDb.count, 10)
        }
        let qr = WifiJamServer.generateQRCode(from: "http://192.168.1.25:54321/jam/abc123")
        XCTAssertNotNil(qr)
    }
}
