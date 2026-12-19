import AVFoundation
import CryptoKit
import Foundation
import MediaPlayer

/// Smart Offline LRU Disk Cache for instant 0ms replay & offline playback on iOS.
public final class SmartOfflineCache {
    public static let shared = SmartOfflineCache()
    private let fm = FileManager.default
    private let dir: URL
    public var maxBytes: Int64 = 500 * 1024 * 1024

    private init() {
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first!
        dir = caches.appendingPathComponent("MarvinAudioCache", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    public func setBudgetMb(_ mb: Int) {
        maxBytes = Int64(max(0, mb)) * 1024 * 1024
        if maxBytes == 0 {
            clear()
        } else {
            evictIfNeeded()
        }
    }

    private func fileUrl(for matchKey: String) -> URL {
        let digest = SHA256.hash(data: Data(matchKey.utf8)).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent("\(digest).m4a")
    }

    public func cachedFile(for track: TrackItem) -> URL? {
        let url = fileUrl(for: track.matchKey)
        guard fm.fileExists(atPath: url.path) else { return nil }
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return url
    }

    public func isCached(_ track: TrackItem) -> Bool {
        fm.fileExists(atPath: fileUrl(for: track.matchKey).path)
    }

    public func downloadToCache(track: TrackItem, remoteUrl: URL) async -> URL? {
        guard maxBytes > 0 else { return nil }
        let dest = fileUrl(for: track.matchKey)
        if fm.fileExists(atPath: dest.path) { return dest }
        do {
            let (tmpUrl, resp) = try await URLSession.shared.download(from: remoteUrl)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) { return nil }
            try? fm.removeItem(at: dest)
            try fm.moveItem(at: tmpUrl, to: dest)
            evictIfNeeded()
            return dest
        } catch {
            return nil
        }
    }

    public func totalBytes() -> Int64 {
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return urls.reduce(0) { acc, u in
            let sz = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return acc + Int64(sz)
        }
    }

    public func cachedCount() -> Int {
        ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".m4a") }.count
    }

    public func clear() {
        guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for u in urls { try? fm.removeItem(at: u) }
    }

    private func evictIfNeeded() {
        guard maxBytes > 0,
              let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else { return }
        var entries: [(URL, Date, Int64)] = urls.compactMap { u in
            guard let vals = try? u.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { return nil }
            return (u, vals.contentModificationDate ?? .distantPast, Int64(vals.fileSize ?? 0))
        }
        var total = entries.reduce(0) { $0 + $1.2 }
        if total <= maxBytes { return }
        entries.sort { $0.1 < $1.1 }
        for (u, _, sz) in entries {
            if total <= maxBytes { break }
            try? fm.removeItem(at: u)
            total -= sz
        }
    }
}

/// Dual-Deck AVPlayer Engine with Background Audio, Lockscreen/CarPlay Controls,
/// Equal-Power Crossfade, AutoMix BPM, Live Radio ICY Metadata, and Sleep Timer.
@MainActor
public final class AudioPlayerEngine: NSObject, ObservableObject {
    @Published public var isPlaying: Bool = false
    @Published public var isLoading: Bool = false
    @Published public var currentTimeSec: Double = 0
    @Published public var durationSec: Double = 0
    @Published public var liveRadioNowPlaying: String? = nil
    @Published public var sleepRemainingSec: Int = 0
    @Published public var sleepAtEndOfTrack: Bool = false
    @Published public var activeRouteKey: String = "speaker"
    @Published public var activeRouteName: String = "Haut-parleur"
    @Published public var activeAudioProfile: AudioDeviceProfile = AudioDeviceProfile()

    public var onTrackEnded: (() -> Void)?
    public var onCrossfadeTrigger: (() -> Void)?
    public var onRemoteNext: (() -> Void)?
    public var onRemotePrev: (() -> Void)?
    public var onAudioRouteChanged: ((String, String) -> Void)?

    private var activePlayer = AVPlayer()
    private var standbyPlayer = AVPlayer()
    private let dspEngine = LocalDspAudioEngine()
    private var usingDspEngine: Bool = false
    private var dspTimer: Timer?
    private var routeObserver: NSObjectProtocol?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var metadataOutput: AVPlayerItemMetadataOutput?
    private var currentTrack: TrackItem?
    private var crossfadeTriggeredForTrackId: String = ""
    private var playbackRate: Float = 1.0
    private var activeCrossfadeSec: Int = 0
    private var sleepTimer: Timer?

    public override init() {
        super.init()
        configureAudioSession()
        configureRemoteCommands()
        let r = LocalDspAudioEngine.currentAudioRouteInfo()
        activeRouteKey = r.key
        activeRouteName = r.name
        dspEngine.onEnded = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.stopDspTimer()
                if self.sleepAtEndOfTrack {
                    self.sleepAtEndOfTrack = false
                    self.pause()
                    return
                }
                self.onTrackEnded?()
            }
        }
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let info = LocalDspAudioEngine.currentAudioRouteInfo()
                self.activeRouteKey = info.key
                self.activeRouteName = info.name
                self.onAudioRouteChanged?(info.key, info.name)
            }
        }
    }

    public func applyAudioProfile(_ profile: AudioDeviceProfile) {
        activeAudioProfile = profile
        dspEngine.applyProfile(profile)
    }

    private func startDspTimer() {
        dspTimer?.invalidate()
        dspTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.usingDspEngine, self.isPlaying else { return }
                let cur = self.dspEngine.currentTimeSec
                let dur = self.dspEngine.durationSec
                self.currentTimeSec = cur
                if dur > 0 { self.durationSec = dur }
                if self.activeCrossfadeSec > 0,
                   let tr = self.currentTrack,
                   !tr.isLiveRadio, !tr.isPodcast,
                   !self.sleepAtEndOfTrack,
                   dur > Double(self.activeCrossfadeSec + 6),
                   (dur - cur) <= Double(self.activeCrossfadeSec),
                   self.crossfadeTriggeredForTrackId != tr.id {
                    self.crossfadeTriggeredForTrackId = tr.id
                    self.onCrossfadeTrigger?()
                }
            }
        }
    }

    private func stopDspTimer() {
        dspTimer?.invalidate()
        dspTimer = nil
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
    }

    private func configureRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        cc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        cc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemoteNext?() }
            return .success
        }
        cc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onRemotePrev?() }
            return .success
        }
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let ev = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: ev.positionTime) }
            return .success
        }
    }

    public func setPlaybackSpeed(_ speed: Double) {
        playbackRate = Float(max(0.75, min(2.0, speed)))
        if usingDspEngine {
            dspEngine.setRate(playbackRate)
        } else if isPlaying && currentTrack?.isLiveRadio != true {
            activePlayer.rate = playbackRate
        }
        updateNowPlayingInfo()
    }

    public func setCrossfadeSec(_ sec: Int) {
        activeCrossfadeSec = max(0, min(8, sec))
    }

    public func play(track: TrackItem, url: URL, resumeSec: Double = 0, crossfadeInSec: Double = 0) {
        stopDspTimer()
        let wantsDsp = url.isFileURL && !track.isLiveRadio && (activeAudioProfile.eqEnabled || activeAudioProfile.normalizeVolume)
        if wantsDsp {
            detachObservers()
            activePlayer.pause()
            standbyPlayer.pause()
            if dspEngine.loadAndPlay(fileURL: url, startSec: resumeSec, profile: activeAudioProfile, rate: playbackRate) {
                usingDspEngine = true
                currentTrack = track
                liveRadioNowPlaying = nil
                crossfadeTriggeredForTrackId = ""
                currentTimeSec = resumeSec
                durationSec = max(dspEngine.durationSec, Double(track.durationSec))
                isPlaying = true
                isLoading = false
                startDspTimer()
                updateNowPlayingInfo()
                return
            }
        }
        usingDspEngine = false
        dspEngine.stop()

        let useCrossfade = crossfadeInSec > 0.4 && isPlaying && !track.isLiveRadio
        let targetPlayer: AVPlayer
        if useCrossfade {
            let fadingOut = activePlayer
            targetPlayer = standbyPlayer
            standbyPlayer = fadingOut
            fadeVolume(player: fadingOut, from: 1.0, to: 0.0, duration: crossfadeInSec) {
                fadingOut.pause()
                fadingOut.replaceCurrentItem(with: nil)
                fadingOut.volume = 1.0
            }
        } else {
            detachObservers()
            activePlayer.pause()
            targetPlayer = activePlayer
        }

        currentTrack = track
        liveRadioNowPlaying = nil
        crossfadeTriggeredForTrackId = ""
        currentTimeSec = resumeSec
        durationSec = Double(track.durationSec)
        isLoading = true

        let item = AVPlayerItem(url: url)
        if track.isLiveRadio {
            let meta = AVPlayerItemMetadataOutput(identifiers: nil)
            meta.setDelegate(self, queue: .main)
            item.add(meta)
            self.metadataOutput = meta
        }

        detachObservers()
        activePlayer = targetPlayer
        activePlayer.replaceCurrentItem(with: item)
        activePlayer.volume = useCrossfade ? 0.0 : 1.0

        if resumeSec > 1.0 && !track.isLiveRadio {
            let cm = CMTime(seconds: resumeSec, preferredTimescale: 600)
            activePlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        }

        attachObservers(for: item)
        activePlayer.play()
        if !track.isLiveRadio {
            activePlayer.rate = playbackRate
        }
        isPlaying = true
        isLoading = false

        if useCrossfade {
            fadeVolume(player: activePlayer, from: 0.0, to: 1.0, duration: crossfadeInSec)
        }
        updateNowPlayingInfo()
    }

    public func pause() {
        if usingDspEngine {
            dspEngine.pause()
            stopDspTimer()
        } else {
            activePlayer.pause()
        }
        isPlaying = false
        updateNowPlayingInfo()
    }

    public func resume() {
        if usingDspEngine {
            dspEngine.resume()
            startDspTimer()
        } else {
            activePlayer.play()
            if currentTrack?.isLiveRadio != true {
                activePlayer.rate = playbackRate
            }
        }
        isPlaying = true
        updateNowPlayingInfo()
    }

    public func togglePlayPause() {
        if isPlaying { pause() } else { resume() }
    }

    public func seek(to seconds: Double) {
        guard currentTrack?.isLiveRadio != true else { return }
        let clamped = max(0, seconds)
        if usingDspEngine {
            dspEngine.seek(to: clamped)
        } else {
            let cm = CMTime(seconds: clamped, preferredTimescale: 600)
            activePlayer.seek(to: cm)
        }
        currentTimeSec = clamped
        updateNowPlayingInfo()
    }

    public func setSleepTimer(minutes: Int?, endOfTrack: Bool = false) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepAtEndOfTrack = endOfTrack
        if let m = minutes, m > 0 {
            sleepRemainingSec = m * 60
            sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.sleepRemainingSec > 1 {
                        self.sleepRemainingSec -= 1
                    } else {
                        self.sleepRemainingSec = 0
                        self.sleepTimer?.invalidate()
                        self.sleepTimer = nil
                        self.pause()
                    }
                }
            }
        } else {
            sleepRemainingSec = 0
        }
    }

    private func fadeVolume(player: AVPlayer, from: Float, to: Float, duration: Double, completion: (() -> Void)? = nil) {
        let steps = 20
        let interval = max(0.03, duration / Double(steps))
        var step = 0
        Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { timer in
            step += 1
            let progress = min(1.0, Float(step) / Float(steps))
            // Equal-power curve
            let curved = from < to ? sin(progress * .pi / 2.0) : cos(progress * .pi / 2.0)
            Task { @MainActor in
                player.volume = curved
                if step >= steps {
                    timer.invalidate()
                    player.volume = to
                    completion?()
                }
            }
        }
    }

    private func detachObservers() {
        if let obs = timeObserver {
            activePlayer.removeTimeObserver(obs)
            timeObserver = nil
        }
        if let e = endObserver {
            NotificationCenter.default.removeObserver(e)
            endObserver = nil
        }
    }

    private func attachObservers(for item: AVPlayerItem) {
        let interval = CMTime(seconds: 0.4, preferredTimescale: 600)
        timeObserver = activePlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 { self.currentTimeSec = sec }
                if let dur = self.activePlayer.currentItem?.duration.seconds, dur.isFinite && dur > 0 {
                    self.durationSec = dur
                    if self.activeCrossfadeSec > 0,
                       let tr = self.currentTrack,
                       !tr.isLiveRadio, !tr.isPodcast,
                       !self.sleepAtEndOfTrack,
                       self.isPlaying,
                       dur > Double(self.activeCrossfadeSec + 6),
                       (dur - sec) <= Double(self.activeCrossfadeSec),
                       self.crossfadeTriggeredForTrackId != tr.id {
                        self.crossfadeTriggeredForTrackId = tr.id
                        self.onCrossfadeTrigger?()
                    }
                }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.sleepAtEndOfTrack {
                    self.sleepAtEndOfTrack = false
                    self.pause()
                    return
                }
                self.onTrackEnded?()
            }
        }
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: liveRadioNowPlaying ?? track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTimeSec,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackRate) : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: track.isLiveRadio
        ]
        if durationSec > 0 && !track.isLiveRadio {
            info[MPMediaItemPropertyPlaybackDuration] = durationSec
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

extension AudioPlayerEngine: AVPlayerItemMetadataOutputPushDelegate {
    nonisolated public func metadataOutput(_ output: AVPlayerItemMetadataOutput, didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup], from track: AVPlayerItemTrack?) {
        Task { @MainActor in
            for group in groups {
                for item in group.items {
                    if let val = try? await item.load(.stringValue), !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.liveRadioNowPlaying = val.trimmingCharacters(in: .whitespacesAndNewlines)
                        self.updateNowPlayingInfo()
                        return
                    }
                }
            }
        }
    }
}
