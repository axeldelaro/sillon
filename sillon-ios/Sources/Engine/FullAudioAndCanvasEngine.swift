import AVFoundation
import Foundation

// MARK: - 10-Band EQ Presets & Audio Device Profiles (Exact Parity with Android v15)
public enum EqPreset: String, Codable, CaseIterable, Identifiable {
    case flat, car, headphones, studio, bass, vocal, acoustic, electro, custom
    public var id: String { rawValue }

    public static let freqHz: [Float] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    public static let freqLabels: [String] = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    public func label(en: Bool) -> String {
        switch self {
        case .flat: return en ? "Flat" : "Plat"
        case .car: return en ? "Car" : "Voiture"
        case .headphones: return en ? "Headphones" : "Casque"
        case .studio: return "Studio"
        case .bass: return en ? "Bass" : "Basses"
        case .vocal: return en ? "Vocal" : "Voix"
        case .acoustic: return en ? "Acoustic" : "Acoustique"
        case .electro: return en ? "Electro" : "Électro"
        case .custom: return en ? "Custom" : "Perso"
        }
    }

    /// Gains in dB (-12..+12) matching Android normalized bands * 12 dB
    public var bandsDb: [Float] {
        switch self {
        case .flat:       return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .car:        return [7.2, 6.0, 3.6, 0.6, -1.2, 0.6, 2.6, 3.8, 4.6, 3.6]
        case .headphones: return [4.2, 3.0, 1.4, 0.0, 0.6, 1.4, 2.4, 3.4, 4.1, 3.4]
        case .studio:     return [2.2, 1.4, 0.6, 0.0, 0.5, 1.2, 1.9, 2.6, 2.9, 2.2]
        case .bass:       return [10.2, 8.6, 5.8, 2.6, 0.0, 0.0, 1.0, 1.7, 2.2, 1.4]
        case .vocal:      return [-3.0, -1.8, 0.0, 2.6, 5.8, 7.8, 6.6, 3.8, 1.4, 0.0]
        case .acoustic:   return [3.4, 2.6, 1.9, 1.4, 2.2, 2.9, 3.8, 4.6, 4.8, 3.8]
        case .electro:    return [9.0, 7.0, 3.4, -0.6, -2.2, -0.6, 2.9, 5.0, 7.0, 6.2]
        case .custom:     return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        }
    }

    public var defaultBassBoost: Float {
        switch self {
        case .flat, .custom: return 0
        case .car: return 0.38
        case .headphones: return 0.22
        case .studio: return 0.10
        case .bass: return 0.55
        case .vocal: return 0.10
        case .acoustic: return 0.18
        case .electro: return 0.45
        }
    }
}

public struct AudioDeviceProfile: Codable, Equatable, Identifiable {
    public var id: String { deviceKey }
    public var deviceKey: String
    public var deviceName: String
    public var eqEnabled: Bool
    public var preset: EqPreset
    public var bandsDb: [Float]
    public var bassBoost: Float // 0.0 ... 1.0
    public var normalizeVolume: Bool

    public init(
        deviceKey: String = "speaker",
        deviceName: String = "Haut-parleur",
        eqEnabled: Bool = false,
        preset: EqPreset = .flat,
        bandsDb: [Float] = EqPreset.flat.bandsDb,
        bassBoost: Float = 0,
        normalizeVolume: Bool = false
    ) {
        self.deviceKey = deviceKey
        self.deviceName = deviceName
        self.eqEnabled = eqEnabled
        self.preset = preset
        self.bandsDb = bandsDb.count == 10 ? bandsDb : EqPreset.flat.bandsDb
        self.bassBoost = max(0, min(1, bassBoost))
        self.normalizeVolume = normalizeVolume
    }
}

/// Real-time hardware 10-Band EQ + Bass Boost + Dynamic Normalization + Pitch-Preserved Speed Engine
/// built on Apple's native AVAudioEngine for local/cached audio files.
@MainActor
public final class LocalDspAudioEngine: ObservableObject {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 10)
    private let bassFilter = AVAudioUnitEQ(numberOfBands: 1)
    private let normGain = AVAudioUnitEQ(numberOfBands: 1)

    private var audioFile: AVAudioFile?
    private var sampleRate: Double = 44100
    private var totalFrames: AVAudioFramePosition = 0
    private var seekFrameOffset: AVAudioFramePosition = 0
    private var isEngineRunning = false
    private var scheduleToken: Int = 0
    public var isPlaying: Bool = false
    public var onEnded: (() -> Void)?

    public init() {
        setupGraph()
    }

    private func setupGraph() {
        engine.attach(playerNode)
        engine.attach(timePitch)
        engine.attach(eqNode)
        engine.attach(bassFilter)
        engine.attach(normGain)

        for i in 0..<10 {
            let band = eqNode.bands[i]
            band.filterType = (i == 0) ? .lowShelf : (i == 9 ? .highShelf : .parametric)
            band.frequency = EqPreset.freqHz[i]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }
        bassFilter.bands[0].filterType = .lowShelf
        bassFilter.bands[0].frequency = 85
        bassFilter.bands[0].gain = 0
        bassFilter.bands[0].bypass = false

        normGain.bands[0].filterType = .parametric
        normGain.bands[0].frequency = 1000
        normGain.bands[0].gain = 0
        normGain.bands[0].bypass = false

        engine.connect(playerNode, to: timePitch, format: nil)
        engine.connect(timePitch, to: eqNode, format: nil)
        engine.connect(eqNode, to: bassFilter, format: nil)
        engine.connect(bassFilter, to: normGain, format: nil)
        engine.connect(normGain, to: engine.mainMixerNode, format: nil)
    }

    public func applyProfile(_ profile: AudioDeviceProfile) {
        eqNode.bypass = !profile.eqEnabled
        for i in 0..<10 {
            let g = i < profile.bandsDb.count ? max(-12, min(12, profile.bandsDb[i])) : 0
            eqNode.bands[i].gain = profile.eqEnabled ? g : 0
        }
        bassFilter.bypass = !(profile.eqEnabled && profile.bassBoost > 0.01)
        bassFilter.bands[0].gain = profile.eqEnabled ? (profile.bassBoost * 9.0) : 0
        normGain.globalGain = profile.normalizeVolume ? 2.5 : 0.0
    }

    public func setRate(_ rate: Float) {
        timePitch.rate = max(0.5, min(2.0, rate))
    }

    public func setVolume(_ volume: Float) {
        engine.mainMixerNode.outputVolume = max(0, min(1, volume))
    }

    public var durationSec: Double {
        guard sampleRate > 0 else { return 0 }
        return Double(totalFrames) / sampleRate
    }

    public var currentTimeSec: Double {
        guard sampleRate > 0 else { return 0 }
        if let nodeTime = playerNode.lastRenderTime, let playerTime = playerNode.playerTime(forNodeTime: nodeTime) {
            let curFrame = seekFrameOffset + playerTime.sampleTime
            return max(0, min(durationSec, Double(curFrame) / sampleRate))
        }
        return Double(seekFrameOffset) / sampleRate
    }

    public func loadAndPlay(fileURL: URL, startSec: Double = 0, profile: AudioDeviceProfile, rate: Float) -> Bool {
        stop()
        guard let file = try? AVAudioFile(forReading: fileURL) else { return false }
        audioFile = file
        sampleRate = file.processingFormat.sampleRate
        totalFrames = file.length
        applyProfile(profile)
        setRate(rate)
        do {
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
                isEngineRunning = true
            }
        } catch {
            return false
        }
        scheduleFrom(seconds: startSec, autoPlay: true)
        return true
    }

    public func seek(to seconds: Double) {
        let wasPlaying = isPlaying
        scheduleFrom(seconds: seconds, autoPlay: wasPlaying)
    }

    private func scheduleFrom(seconds: Double, autoPlay: Bool) {
        guard let file = audioFile, sampleRate > 0 else { return }
        scheduleToken += 1
        let myTok = scheduleToken
        playerNode.stop()
        let startFrame = max(0, min(totalFrames - 1, AVAudioFramePosition(seconds * sampleRate)))
        let remaining = AVAudioFrameCount(max(0, totalFrames - startFrame))
        guard remaining > 0 else { return }
        seekFrameOffset = startFrame
        playerNode.scheduleSegment(file, startingFrame: startFrame, frameCount: remaining, at: nil) { [weak self] in
            Task { @MainActor in
                guard let self, self.scheduleToken == myTok, self.isPlaying else { return }
                self.isPlaying = false
                self.onEnded?()
            }
        }
        if autoPlay {
            if !engine.isRunning { try? engine.start() }
            playerNode.play()
            isPlaying = true
        }
    }

    public func pause() {
        playerNode.pause()
        isPlaying = false
    }

    public func resume() {
        if !engine.isRunning { try? engine.start() }
        playerNode.play()
        isPlaying = true
    }

    public func stop() {
        scheduleToken += 1
        playerNode.stop()
        isPlaying = false
        audioFile = nil
    }

    public static func currentAudioRouteInfo() -> (key: String, name: String) {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        guard let first = outputs.first else { return ("speaker", "Haut-parleur") }
        let name = first.portName.isEmpty ? "Haut-parleur" : first.portName
        switch first.portType {
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
            return ("bt_\(name.lowercased())", name)
        case .carAudio:
            return ("car_\(name.lowercased())", name)
        case .headphones, .headsetMic, .usbAudio:
            return ("wired_\(name.lowercased())", name)
        default:
            return ("speaker", "Haut-parleur")
        }
    }
}

// MARK: - Multi-Fallback Full-Track Audio & Portrait Video Canvas Resolver
public actor MultiSourceStreamResolver {
    public static let shared = MultiSourceStreamResolver()

    private var cachedScClientId: String?
    private var scClientIdFetchedAt: Date = .distantPast
    private var canvasCache: [String: URL] = [:]

    /// Resolves a SoundCloud public client_id automatically from web JS bundles (cached 6h).
    public func resolveSoundCloudClientId() async -> String? {
        if let cid = cachedScClientId, Date().timeIntervalSince(scClientIdFetchedAt) < 21_600 {
            return cid
        }
        guard let homeUrl = URL(string: "https://soundcloud.com"),
              let (data, _) = try? await URLSession.shared.data(from: homeUrl),
              let html = String(data: data, encoding: .utf8) else { return nil }

        let scriptRegex = try? NSRegularExpression(pattern: #"https://a-v2\.sndcdn\.com/assets/[^"']+\.js"#)
        let ns = html as NSString
        let matches = scriptRegex?.matches(in: html, range: NSRange(location: 0, length: ns.length)) ?? []
        for m in matches.suffix(6).reversed() {
            let jsUrlStr = ns.substring(with: m.range)
            guard let jsUrl = URL(string: jsUrlStr),
                  let (jsData, _) = try? await URLSession.shared.data(from: jsUrl),
                  let jsText = String(data: jsData, encoding: .utf8) else { continue }
            let cidRegex = try? NSRegularExpression(pattern: #"client_id\s*:\s*"([A-Za-z0-9]{24,40})""#)
            let jns = jsText as NSString
            if let cm = cidRegex?.firstMatch(in: jsText, range: NSRange(location: 0, length: jns.length)) {
                let cid = jns.substring(with: cm.range(at: 1))
                cachedScClientId = cid
                scClientIdFetchedAt = Date()
                return cid
            }
        }
        return nil
    }

    /// Searches SoundCloud v2 API for a full-length match (skipping 30s Go+ snips) and returns a direct MP3/HLS URL for AVPlayer.
    public func resolveSoundCloudFullAudio(artist: String, title: String, targetDurationSec: Int) async -> URL? {
        guard let cid = await resolveSoundCloudClientId() else { return nil }
        let query = "\(artist) \(title)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard let enc = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api-v2.soundcloud.com/search/tracks?q=\(enc)&client_id=\(cid)&limit=8"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let collection = root["collection"] as? [[String: Any]] else { return nil }

        for item in collection {
            let policy = (item["policy"] as? String ?? "").uppercased()
            let durMs = item["duration"] as? Int ?? 0
            if policy == "SNIP" || durMs < 45_000 { continue }
            if targetDurationSec > 45 && abs((durMs / 1000) - targetDurationSec) > 90 { continue }
            guard let media = item["media"] as? [String: Any],
                  let transcodings = media["transcodings"] as? [[String: Any]] else { continue }

            // Prefer progressive MP3, then HLS AAC/MP3 (AVPlayer plays HLS natively!)
            let ordered = transcodings.sorted { a, b in
                let pa = ((a["format"] as? [String: Any])?["protocol"] as? String) == "progressive" ? 0 : 1
                let pb = ((b["format"] as? [String: Any])?["protocol"] as? String) == "progressive" ? 0 : 1
                return pa < pb
            }
            for tr in ordered {
                guard let tUrlStr = tr["url"] as? String else { continue }
                let sep = tUrlStr.contains("?") ? "&" : "?"
                guard let resolveUrl = URL(string: "\(tUrlStr)\(sep)client_id=\(cid)"),
                      let (rdata, _) = try? await URLSession.shared.data(from: resolveUrl),
                      let robj = try? JSONSerialization.jsonObject(with: rdata) as? [String: Any],
                      let finalStr = robj["url"] as? String,
                      !finalStr.lowercased().contains("/preview/"),
                      let finalUrl = URL(string: finalStr) else { continue }
                return finalUrl
            }
        }
        return nil
    }

    /// Resolves a SoundCloud direct track/playlist URL via v2 /resolve endpoint.
    public func resolveSoundCloudPageUrl(_ pageUrl: String) async -> [TrackItem] {
        guard let cid = await resolveSoundCloudClientId(),
              let enc = pageUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api-v2.soundcloud.com/resolve?url=\(enc)&client_id=\(cid)"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }

        let rawTracks: [[String: Any]]
        if let arr = root["tracks"] as? [[String: Any]] {
            rawTracks = arr
        } else if root["title"] != nil {
            rawTracks = [root]
        } else {
            return []
        }

        return rawTracks.compactMap { o in
            guard let title = o["title"] as? String, !title.isEmpty else { return nil }
            let id = (o["id"] as? Int).map { "sc_\($0)" } ?? UUID().uuidString
            let artist = ((o["user"] as? [String: Any])?["username"] as? String) ?? "Artiste"
            let dur = (o["duration"] as? Int ?? 0) / 1000
            let art = ((o["artwork_url"] as? String) ?? "").replacingOccurrences(of: "-large.", with: "-t500x500.")
            return TrackItem(id: id, title: title, artist: artist, durationSec: dur, thumbnailUrl: art, source: "soundcloud")
        }
    }

    /// Secondary YouTube audio fallback via public Piped API instances when direct InnerTube rate-limits.
    public func resolvePipedFallbackAudio(videoId: String) async -> URL? {
        let instances = [
            "https://pipedapi.kavin.rocks",
            "https://pipedapi.adminforge.de"
        ]
        for host in instances {
            guard let url = URL(string: "\(host)/streams/\(videoId)") else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 5
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let streams = root["audioStreams"] as? [[String: Any]] else { continue }
            let m4a = streams.filter { (($0["mimeType"] as? String) ?? "").contains("mp4") && ($0["url"] as? String) != nil }
                .sorted { ($0["bitrate"] as? Int ?? 0) > ($1["bitrate"] as? Int ?? 0) }
            if let best = m4a.first?["url"] as? String, let u = URL(string: best) {
                return u
            }
        }
        return nil
    }

    /// Resolves a muted looping Portrait Video Canvas (MP4/HLS) for a track (matches Android CanvasVideoEngine).
    public func resolveCanvasVideoUrl(for track: TrackItem) async -> URL? {
        if track.isLiveRadio || track.isPodcast { return nil }
        if let hit = canvasCache[track.matchKey] { return hit }
        let query = "\(track.artist) \(track.title) official music video"
        guard let searchUrl = URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false") else { return nil }
        let sBody: [String: Any] = [
            "context": ["client": ["clientName": "WEB", "clientVersion": "2.20250101.00.00", "hl": "fr", "gl": "FR"]],
            "query": query
        ]
        var sReq = URLRequest(url: searchUrl)
        sReq.httpMethod = "POST"
        sReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        sReq.httpBody = try? JSONSerialization.data(withJSONObject: sBody)
        guard let (sData, _) = try? await URLSession.shared.data(for: sReq),
              let raw = String(data: sData, encoding: .utf8) else { return nil }
        let regex = try? NSRegularExpression(pattern: #""videoId":"([A-Za-z0-9_-]{11})""#)
        let ns = raw as NSString
        guard let m = regex?.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let videoId = ns.substring(with: m.range(at: 1))

        guard let pUrl = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else { return nil }
        let pBody: [String: Any] = [
            "context": ["client": ["clientName": "IOS", "clientVersion": "20.10.4", "hl": "fr", "gl": "FR"]],
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        var pReq = URLRequest(url: pUrl)
        pReq.httpMethod = "POST"
        pReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pReq.setValue("com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3 like Mac OS X;)", forHTTPHeaderField: "User-Agent")
        pReq.httpBody = try? JSONSerialization.data(withJSONObject: pBody)
        guard let (pData, _) = try? await URLSession.shared.data(for: pReq),
              let root = try? JSONSerialization.jsonObject(with: pData) as? [String: Any],
              let streaming = root["streamingData"] as? [String: Any] else { return nil }

        let adaptive = (streaming["adaptiveFormats"] as? [[String: Any]]) ?? []
        let mp4Video = adaptive.filter {
            let mt = ($0["mimeType"] as? String ?? "")
            let h = ($0["height"] as? Int ?? 0)
            return mt.hasPrefix("video/mp4") && ($0["url"] as? String) != nil && h >= 360 && h <= 720
        }.sorted { ($0["height"] as? Int ?? 0) < ($1["height"] as? Int ?? 0) }
        if let best = mp4Video.first?["url"] as? String, let u = URL(string: best) {
            canvasCache[track.matchKey] = u
            return u
        }
        if let hls = streaming["hlsManifestUrl"] as? String, let u = URL(string: hls) {
            canvasCache[track.matchKey] = u
            return u
        }
        return nil
    }
}
