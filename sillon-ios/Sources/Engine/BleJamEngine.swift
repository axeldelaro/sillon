import CoreBluetooth
import Foundation

public struct NearbyJamBeacon: Equatable {
    public let protocolVersion: Int
    public let shortCode: String
    public let hostName: String
}

public struct DiscoveredNearbyHost: Identifiable, Equatable {
    public let id: UUID
    public let shortCode: String
    public let hostName: String
    public let rssi: Int
    public let lastSeen: Date
}

public struct RemoteJamTrack: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let artist: String
    public let thumbnailUrl: String
    public let durationSec: Int
    public let isCurrent: Bool
    public let addedBy: String
    public let votes: Int
}

public struct RemoteJamState: Equatable {
    public var hostName: String = ""
    public var isPlaying: Bool = false
    public var sharedControls: Bool = false
    public var currentTrack: RemoteJamTrack? = nil
    public var queue: [RemoteJamTrack] = []
    public var guestCount: Int = 0
}

/// Wire-compatible BLE Nearby Jam protocol shared bit-for-bit with MARVIN Android v15.0.0.
public enum BleJamProtocol {
    public static let protocolVersion: UInt8 = 0x01
    public static let maxBeaconBytes: Int = 20
    public static let frameHeaderBytes: Int = 4

    public static let serviceUUID = CBUUID(string: "7d41c000-8e3a-4b12-9a51-6d617276696e")
    public static let rxCharUUID  = CBUUID(string: "7d41c001-8e3a-4b12-9a51-6d617276696e")
    public static let txCharUUID  = CBUUID(string: "7d41c002-8e3a-4b12-9a51-6d617276696e")

    public static func encodeBeacon(shortCode: String, hostName: String) -> Data {
        let filtered = shortCode.uppercased().filter { ($0 >= "A" && $0 <= "Z") || ($0 >= "0" && $0 <= "9") }
        let padded = String((filtered + "000000").prefix(6))
        let cleanName = hostName.trimmingCharacters(in: .whitespacesAndNewlines)
        let nameStr = cleanName.isEmpty ? "Hote" : cleanName
        let nameData = truncateUtf8(nameStr, maxBytes: maxBeaconBytes - 7)

        var out = Data()
        out.append(protocolVersion)
        out.append(contentsOf: padded.utf8)
        out.append(nameData)
        return out
    }

    public static func decodeBeacon(_ data: Data) -> NearbyJamBeacon? {
        let bytes = Array(data)
        guard bytes.count >= 7, bytes[0] == protocolVersion else { return nil }
        let rawCode = String(bytes: bytes[1..<7], encoding: .ascii)?
            .uppercased()
            .filter { ($0 >= "A" && $0 <= "Z") || ($0 >= "0" && $0 <= "9") } ?? ""
        guard rawCode.count == 6 else { return nil }
        let formatted = "\(rawCode.prefix(3))-\(rawCode.suffix(3))"
        let name: String
        if bytes.count > 7, let decoded = String(bytes: bytes[7...], encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !decoded.isEmpty {
            name = decoded
        } else {
            name = "Session Jam"
        }
        return NearbyJamBeacon(protocolVersion: Int(protocolVersion), shortCode: formatted, hostName: name)
    }

    /// Fallback parser for iOS Peripheral localName ("MV-ABC123 Host") since iOS CBPeripheralManager
    /// only allows advertising LocalName and ServiceUUIDs (no custom ServiceData in foreground/background).
    public static func decodeLocalName(_ localName: String) -> NearbyJamBeacon? {
        guard localName.hasPrefix("MV-") else { return nil }
        let rest = String(localName.dropFirst(3))
        let parts = rest.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard let codePart = parts.first else { return nil }
        let cleanCode = String(codePart).uppercased().filter { ($0 >= "A" && $0 <= "Z") || ($0 >= "0" && $0 <= "9") }
        guard cleanCode.count == 6 else { return nil }
        let formatted = "\(cleanCode.prefix(3))-\(cleanCode.suffix(3))"
        let host = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : "Session Jam"
        return NearbyJamBeacon(protocolVersion: 1, shortCode: formatted, hostName: host.isEmpty ? "Session Jam" : host)
    }

    private static func truncateUtf8(_ text: String, maxBytes: Int) -> Data {
        var result = Data()
        for scalar in text.unicodeScalars {
            let bytes = Array(String(scalar).utf8)
            if result.count + bytes.count > maxBytes { break }
            result.append(contentsOf: bytes)
        }
        return result
    }

    public static func parseRemoteJamState(_ obj: [String: Any]) -> RemoteJamState {
        let cur = (obj["current"] as? [String: Any]).flatMap { parseTrack($0, isCurrentDefault: true) }
        let rawQueue = (obj["queue"] as? [[String: Any]]) ?? []
        let queue = rawQueue.compactMap { parseTrack($0, isCurrentDefault: false) }
        return RemoteJamState(
            hostName: (obj["hostName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            isPlaying: obj["isPlaying"] as? Bool ?? false,
            sharedControls: obj["sharedControls"] as? Bool ?? false,
            currentTrack: cur,
            queue: queue,
            guestCount: max(0, obj["guestCount"] as? Int ?? 0)
        )
    }

    private static func parseTrack(_ o: [String: Any], isCurrentDefault: Bool) -> RemoteJamTrack? {
        let title = (o["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let artist = (o["artist"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let id = (o["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return RemoteJamTrack(
            id: id.isEmpty ? "\(artist)_\(title)" : id,
            title: title,
            artist: artist,
            thumbnailUrl: (o["thumbnailUrl"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            durationSec: max(0, o["durationSec"] as? Int ?? 0),
            isCurrent: o["isCurrent"] as? Bool ?? isCurrentDefault,
            addedBy: (o["addedBy"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            votes: max(0, o["votes"] as? Int ?? 0)
        )
    }
}

/// 4-byte reliable chunk framer bit-for-bit identical to Android BleJamFramer.
public enum BleJamFramer {
    private static let flagStart: UInt8 = 0x01
    private static let flagEnd: UInt8 = 0x02

    public static func chunkMessage(msgId: Int, payload: Data, maxChunkSize: Int = 20) -> [Data] {
        let safeMax = max(16, maxChunkSize)
        let bodyCap = safeMax - BleJamProtocol.frameHeaderBytes
        let id16 = UInt16(msgId & 0xFFFF)
        let hi = UInt8((id16 >> 8) & 0xFF)
        let lo = UInt8(id16 & 0xFF)

        if payload.isEmpty {
            return [Data([flagStart | flagEnd, 0, hi, lo])]
        }
        var chunks: [Data] = []
        var offset = 0
        var seq: UInt8 = 0
        while offset < payload.count {
            let end = min(offset + bodyCap, payload.count)
            var flags: UInt8 = 0
            if offset == 0 { flags |= flagStart }
            if end == payload.count { flags |= flagEnd }
            var frame = Data(capacity: BleJamProtocol.frameHeaderBytes + (end - offset))
            frame.append(flags)
            frame.append(seq)
            frame.append(hi)
            frame.append(lo)
            frame.append(payload[offset..<end])
            chunks.append(frame)
            offset = end
            seq = seq &+ 1
        }
        return chunks
    }

    public final class FrameReassembler {
        private struct Pending {
            var msgId: UInt16
            var expectedSeq: UInt8
            var buffer: Data
        }
        private var pendingByPeer: [String: Pending] = [:]
        private let maxBytes: Int

        public init(maxMessageBytes: Int = 65_536) {
            self.maxBytes = maxMessageBytes
        }

        public func feed(peerKey: String, frame: Data) -> Data? {
            let bytes = Array(frame)
            guard bytes.count >= BleJamProtocol.frameHeaderBytes else { return nil }
            let flags = bytes[0]
            let seq = bytes[1]
            let msgId = (UInt16(bytes[2]) << 8) | UInt16(bytes[3])
            let isStart = (flags & flagStart) != 0
            let isEnd = (flags & flagEnd) != 0
            let body = Data(bytes.dropFirst(BleJamProtocol.frameHeaderBytes))

            var entry: Pending
            if isStart {
                guard seq == 0 else {
                    pendingByPeer.removeValue(forKey: peerKey)
                    return nil
                }
                entry = Pending(msgId: msgId, expectedSeq: 0, buffer: Data())
            } else {
                guard let existing = pendingByPeer[peerKey], existing.msgId == msgId, existing.expectedSeq == seq else {
                    pendingByPeer.removeValue(forKey: peerKey)
                    return nil
                }
                entry = existing
            }

            if entry.buffer.count + body.count > maxBytes {
                pendingByPeer.removeValue(forKey: peerKey)
                return nil
            }
            entry.buffer.append(body)
            entry.expectedSeq = seq &+ 1
            if isEnd {
                pendingByPeer.removeValue(forKey: peerKey)
                return entry.buffer
            }
            pendingByPeer[peerKey] = entry
            return nil
        }

        public func clearAll() { pendingByPeer.removeAll() }
    }
}

/// CoreBluetooth Dual-Role Manager (Host CBPeripheralManager + Guest CBCentralManager).
@MainActor
public final class BleJamManager: NSObject, ObservableObject {
    @Published public var isHosting: Bool = false
    @Published public var hostShortCode: String = ""
    @Published public var hostSharedControls: Bool = false
    @Published public var hostGuests: [String] = []
    @Published public var hostStatusText: String = ""

    @Published public var isScanning: Bool = false
    @Published public var discoveredHosts: [DiscoveredNearbyHost] = []
    @Published public var connectedHostName: String? = nil
    @Published public var remoteState: RemoteJamState? = nil
    @Published public var guestStatusText: String = ""

    public var onHostRpcCommand: (([String: Any]) -> [String: Any])?
    public var buildCompactHostState: (() -> [String: Any])?

    private var peripheralManager: CBPeripheralManager?
    private var centralManager: CBCentralManager?
    private var rxChar: CBMutableCharacteristic?
    private var txChar: CBMutableCharacteristic?
    private var subscribedCentrals: [CBCentral] = []
    private var hostMsgSeq: Int = 1
    private var hostReassembler = BleJamFramer.FrameReassembler()
    private var pendingHostHostName: String = "MARVIN"
    private var hostPendingChunks: [(Data, [CBCentral]?)] = []

    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var guestRxChar: CBCharacteristic?
    private var guestTxChar: CBCharacteristic?
    private var guestReassembler = BleJamFramer.FrameReassembler()
    private var guestMsgSeq: Int = 1
    private var guestNickname: String = "Invité"

    public override init() {
        super.init()
    }

    // MARK: - Host Mode
    public func startHosting(hostName: String, sharedControls: Bool) {
        stopGuestConnection()
        self.pendingHostHostName = hostName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "MARVIN" : hostName
        self.hostSharedControls = sharedControls
        self.hostShortCode = Self.generateShortCode()
        self.hostGuests = []
        self.hostStatusText = "Activation Bluetooth…"
        self.isHosting = true

        if peripheralManager == nil {
            peripheralManager = CBPeripheralManager(delegate: self, queue: .main)
        } else if peripheralManager?.state == .poweredOn {
            publishGattServiceAndAdvertise()
        }
    }

    public func stopHosting() {
        peripheralManager?.stopAdvertising()
        peripheralManager?.removeAllServices()
        subscribedCentrals.removeAll()
        hostPendingChunks.removeAll()
        hostReassembler.clearAll()
        isHosting = false
        hostGuests = []
        hostStatusText = ""
    }

    public func broadcastHostState() {
        guard isHosting, let tx = txChar, let pm = peripheralManager, !subscribedCentrals.isEmpty else { return }
        guard let stateObj = buildCompactHostState?() else { return }
        var payloadObj = stateObj
        payloadObj["event"] = "state"
        sendJsonFromHost(payloadObj, to: nil, tx: tx, pm: pm)
    }

    private func publishGattServiceAndAdvertise() {
        guard let pm = peripheralManager, pm.state == .poweredOn else { return }
        pm.removeAllServices()
        let rx = CBMutableCharacteristic(
            type: BleJamProtocol.rxCharUUID,
            properties: [.write, .writeWithoutResponse],
            value: nil,
            permissions: [.writeable]
        )
        let tx = CBMutableCharacteristic(
            type: BleJamProtocol.txCharUUID,
            properties: [.notify, .read],
            value: nil,
            permissions: [.readable]
        )
        let service = CBMutableService(type: BleJamProtocol.serviceUUID, primary: true)
        service.characteristics = [rx, tx]
        self.rxChar = rx
        self.txChar = tx
        pm.add(service)
        let compactCode = hostShortCode.replacingOccurrences(of: "-", with: "")
        let advName = "MV-\(compactCode) \(String(pendingHostHostName.prefix(12)))"
        pm.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [BleJamProtocol.serviceUUID],
            CBAdvertisementDataLocalNameKey: advName
        ])
        hostStatusText = "Visible à proximité (\(hostShortCode))"
    }

    private func sendJsonFromHost(_ obj: [String: Any], to centrals: [CBCentral]?, tx: CBMutableCharacteristic, pm: CBPeripheralManager) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        let mtu = max(20, (centrals?.first?.maximumUpdateValueLength ?? subscribedCentrals.first?.maximumUpdateValueLength ?? 20))
        hostMsgSeq = (hostMsgSeq + 1) & 0xFFFF
        let chunks = BleJamFramer.chunkMessage(msgId: hostMsgSeq, payload: data, maxChunkSize: min(mtu, 180))
        for c in chunks {
            hostPendingChunks.append((c, centrals))
        }
        flushHostPendingChunks(pm: pm, tx: tx)
    }

    private func flushHostPendingChunks(pm: CBPeripheralManager, tx: CBMutableCharacteristic) {
        while !hostPendingChunks.isEmpty {
            let next = hostPendingChunks[0]
            if pm.updateValue(next.0, for: tx, onSubscribedCentrals: next.1) {
                hostPendingChunks.removeFirst()
            } else {
                break
            }
        }
    }

    // MARK: - Guest Mode (Scan & Connect to Android OR iPhone MARVIN hosts!)
    public func startScanning() {
        discoveredHosts = []
        guestStatusText = "Recherche des sessions MARVIN proches…"
        isScanning = true
        if centralManager == nil {
            centralManager = CBCentralManager(delegate: self, queue: .main)
        } else if centralManager?.state == .poweredOn {
            centralManager?.scanForPeripherals(
                withServices: [BleJamProtocol.serviceUUID],
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
            )
        }
    }

    public func stopScanning() {
        centralManager?.stopScan()
        isScanning = false
    }

    public func connectToHost(_ host: DiscoveredNearbyHost, nickname: String) {
        guard let periph = peripheralsById[host.id], let cm = centralManager else { return }
        stopScanning()
        guestNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Invité" : nickname
        connectedHostName = host.hostName
        guestStatusText = "Connexion à \(host.hostName)…"
        connectedPeripheral = periph
        periph.delegate = self
        cm.connect(periph, options: nil)
    }

    public func stopGuestConnection() {
        if let p = connectedPeripheral {
            centralManager?.cancelPeripheralConnection(p)
        }
        connectedPeripheral = nil
        guestRxChar = nil
        guestTxChar = nil
        connectedHostName = nil
        remoteState = nil
        guestStatusText = ""
        guestReassembler.clearAll()
    }

    public func sendGuestAddTrack(_ track: TrackItem) {
        let trackDict: [String: Any] = [
            "id": track.id,
            "title": track.title,
            "artist": track.artist,
            "album": track.album,
            "durationSec": track.durationSec,
            "thumbnailUrl": track.thumbnailUrl,
            "previewUrl": track.previewUrl,
            "source": track.source,
            "directUrl": track.directUrl ?? ""
        ]
        sendGuestRpc(["op": "add", "name": guestNickname, "track": trackDict])
    }

    public func sendGuestVote(trackId: String) {
        sendGuestRpc(["op": "vote", "trackId": trackId, "name": guestNickname])
    }

    public func sendGuestControl(_ action: String) {
        sendGuestRpc(["op": "control", "action": action, "name": guestNickname])
    }

    private func sendGuestRpc(_ obj: [String: Any]) {
        guard let periph = connectedPeripheral, let rx = guestRxChar else { return }
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        let maxLen = max(20, min(periph.maximumWriteValueLength(for: .withResponse), 180))
        guestMsgSeq = (guestMsgSeq + 1) & 0xFFFF
        let chunks = BleJamFramer.chunkMessage(msgId: guestMsgSeq, payload: data, maxChunkSize: maxLen)
        let writeType: CBCharacteristicWriteType = rx.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        for chunk in chunks {
            periph.writeValue(chunk, for: rx, type: writeType)
        }
    }

    private static func generateShortCode() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let s = (0..<6).map { _ in chars.randomElement()! }
        return "\(String(s[0..<3]))-\(String(s[3..<6]))"
    }
}

extension BleJamManager: CBPeripheralManagerDelegate {
    nonisolated public func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        Task { @MainActor in
            if peripheral.state == .poweredOn && self.isHosting {
                self.publishGattServiceAndAdvertise()
            } else if peripheral.state != .poweredOn && self.isHosting {
                self.hostStatusText = "Activez le Bluetooth pour héberger"
            }
        }
    }

    nonisolated public func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        Task { @MainActor in
            if !self.subscribedCentrals.contains(where: { $0.identifier == central.identifier }) {
                self.subscribedCentrals.append(central)
            }
            self.broadcastHostState()
        }
    }

    nonisolated public func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        Task { @MainActor in
            self.subscribedCentrals.removeAll(where: { $0.identifier == central.identifier })
        }
    }

    nonisolated public func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        Task { @MainActor in
            if let tx = self.txChar {
                self.flushHostPendingChunks(pm: peripheral, tx: tx)
            }
        }
    }

    nonisolated public func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        Task { @MainActor in
            for req in requests {
                if let val = req.value, let full = self.hostReassembler.feed(peerKey: req.central.identifier.uuidString, frame: val) {
                    if let obj = (try? JSONSerialization.jsonObject(with: full)) as? [String: Any] {
                        if let name = obj["name"] as? String, !name.isEmpty, !self.hostGuests.contains(name) {
                            self.hostGuests.append(name)
                        }
                        if let resp = self.onHostRpcCommand?(obj), let tx = self.txChar {
                            self.sendJsonFromHost(resp, to: [req.central], tx: tx, pm: peripheral)
                        }
                        self.broadcastHostState()
                    }
                }
                peripheral.respond(to: req, withResult: .success)
            }
        }
    }
}

extension BleJamManager: CBCentralManagerDelegate {
    nonisolated public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            if central.state == .poweredOn && self.isScanning {
                central.scanForPeripherals(
                    withServices: [BleJamProtocol.serviceUUID],
                    options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
                )
            } else if central.state != .poweredOn && self.isScanning {
                self.guestStatusText = "Activez le Bluetooth pour scanner"
            }
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        Task { @MainActor in
            var beacon: NearbyJamBeacon? = nil
            if let serviceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data],
               let raw = serviceData[BleJamProtocol.serviceUUID] {
                beacon = BleJamProtocol.decodeBeacon(raw)
            }
            if beacon == nil, let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name {
                beacon = BleJamProtocol.decodeLocalName(localName)
            }
            let finalCode = beacon?.shortCode ?? "JAM-BLE"
            let finalHost = beacon?.hostName ?? (peripheral.name ?? "Appareil MARVIN")
            self.peripheralsById[peripheral.identifier] = peripheral
            let item = DiscoveredNearbyHost(
                id: peripheral.identifier,
                shortCode: finalCode,
                hostName: finalHost,
                rssi: RSSI.intValue,
                lastSeen: Date()
            )
            if let idx = self.discoveredHosts.firstIndex(where: { $0.id == item.id }) {
                self.discoveredHosts[idx] = item
            } else {
                self.discoveredHosts.append(item)
            }
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            self.guestStatusText = "Connecté · Synchronisation…"
            peripheral.discoverServices([BleJamProtocol.serviceUUID])
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            if self.connectedPeripheral?.identifier == peripheral.identifier {
                self.connectedPeripheral = nil
                self.connectedHostName = nil
                self.remoteState = nil
                self.guestStatusText = "Déconnecté de la session"
            }
        }
    }
}

extension BleJamManager: CBPeripheralDelegate {
    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            guard let services = peripheral.services else { return }
            for s in services where s.uuid == BleJamProtocol.serviceUUID {
                peripheral.discoverCharacteristics([BleJamProtocol.rxCharUUID, BleJamProtocol.txCharUUID], for: s)
            }
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            guard let chars = service.characteristics else { return }
            for c in chars {
                if c.uuid == BleJamProtocol.rxCharUUID { self.guestRxChar = c }
                if c.uuid == BleJamProtocol.txCharUUID {
                    self.guestTxChar = c
                    peripheral.setNotifyValue(true, for: c)
                }
            }
            if self.guestRxChar != nil && self.guestTxChar != nil {
                self.guestStatusText = "Connecté à \(self.connectedHostName ?? "Session Jam")"
                self.sendGuestRpc(["op": "join", "name": self.guestNickname])
            }
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            guard characteristic.uuid == BleJamProtocol.txCharUUID, let data = characteristic.value else { return }
            guard let full = self.guestReassembler.feed(peerKey: peripheral.identifier.uuidString, frame: data) else { return }
            guard let obj = (try? JSONSerialization.jsonObject(with: full)) as? [String: Any] else { return }
            if (obj["event"] as? String) == "kicked" {
                self.stopGuestConnection()
                self.guestStatusText = "Retiré de la session par l'hôte"
                return
            }
            if let stateDict = obj["state"] as? [String: Any] {
                self.remoteState = BleJamProtocol.parseRemoteJamState(stateDict)
            } else if obj["queue"] != nil || obj["hostName"] != nil {
                self.remoteState = BleJamProtocol.parseRemoteJamState(obj)
            }
        }
    }
}
