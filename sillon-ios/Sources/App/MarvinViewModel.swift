import AVFoundation
import Combine
import Foundation
import SwiftUI
import UIKit

@MainActor
public final class MarvinViewModel: ObservableObject {
    @Published public var settings: AppSettings = AppSettings()
    @Published public var playlists: [UserPlaylist] = []
    @Published public var followedArtists: [FollowedArtist] = []
    @Published public var favoriteRadios: [RadioStation] = []
    @Published public var podcastSubs: [PodcastShow] = []
    @Published public var stats: ListeningStats = ListeningStats()
    @Published public var personalMixes: [PersonalMix] = []

    // Home & Discovery
    @Published public var trendingTracks: [TrackItem] = []
    @Published public var forYouTracks: [TrackItem] = []
    @Published public var activeFlowMood: FlowMood? = nil

    // Search
    @Published public var searchQuery: String = ""
    @Published public var searchResult: UnifiedSearchResult = UnifiedSearchResult()
    @Published public var isSearching: Bool = false

    // Playback & Queue
    @Published public var currentTrack: TrackItem? = nil
    @Published public var queue: [TrackItem] = []
    @Published public var queueIndex: Int = -1
    @Published public var shuffleEnabled: Bool = false
    @Published public var repeatMode: Int = 0 // 0=off, 1=all, 2=one
    @Published public var syncedLyrics: [LyricLine] = []
    @Published public var plainLyrics: String = ""
    @Published public var canvasVideoUrl: URL? = nil
    @Published public var cloudSession: CloudSessionCredentials? = nil
    @Published public var lastRecoveryCode: String? = nil
    @Published public var toastMessage: String? = nil

    // Engines
    public let player = AudioPlayerEngine()
    public let bleJam = BleJamManager()
    public let wifiJam = WifiJamServer()
    private var unshuffledQueue: [TrackItem] = []
    private var resumePositions: [String: Double] = [:]
    private var playbackToken: Int = 0
    private var quizPlayer = AVPlayer()
    private var cancellables = Set<AnyCancellable>()

    private let storeDir: URL

    public init() {
        let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        storeDir = appSup.appendingPathComponent("Marvin", isDirectory: true)
        try? FileManager.default.createDirectory(at: storeDir, withIntermediateDirectories: true)

        loadPersistedState()
        if !playlists.contains(where: { $0.isFavorites }) {
            playlists.insert(UserPlaylist(id: "favorites", name: "Titres likés", tracks: [], isFavorites: true), at: 0)
        }

        SmartOfflineCache.shared.setBudgetMb(settings.smartOfflineBudgetMb)
        player.setPlaybackSpeed(settings.playbackSpeed)
        player.setCrossfadeSec(settings.crossfadeSec)
        applyActiveRouteProfile(routeKey: player.activeRouteKey, routeName: player.activeRouteName)

        player.onTrackEnded = { [weak self] in self?.playNext(fromEnded: true, crossfade: false) }
        player.onCrossfadeTrigger = { [weak self] in self?.playNext(fromEnded: false, crossfade: true) }
        player.onRemoteNext = { [weak self] in self?.playNext(fromEnded: false, crossfade: false) }
        player.onRemotePrev = { [weak self] in self?.playPrevious() }
        player.onAudioRouteChanged = { [weak self] key, name in
            self?.applyActiveRouteProfile(routeKey: key, routeName: name)
        }

        setupBleJamCallbacks()
        player.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        bleJam.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        wifiJam.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        Task { await loadInitialCatalog() }
    }

    public var isEnglish: Bool { settings.language == .en }
    public var palette: MarvinThemePalette { settings.theme.palette }

    public func showToast(_ text: String) {
        toastMessage = text
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self.toastMessage == text { self.toastMessage = nil }
        }
    }

    // MARK: - Catalog & Home Hydration
    public func loadInitialCatalog() async {
        guard !settings.offlineMode else { return }
        let chart = await CatalogEngine.shared.fetchChartTracks(genreId: 0, hideExplicit: settings.hideExplicit)
        trendingTracks = chart
        forYouTracks = Array(chart.shuffled().prefix(16))
        await refreshPersonalMixes()
    }

    public func refreshPersonalMixes() async {
        guard !settings.offlineMode else { return }
        let seeds = collectSeedArtistNames()
        let known = Set(playlists.flatMap(\.tracks).map(\.matchKey) + stats.recentTracks.map(\.matchKey))
        let mixes = await CatalogEngine.shared.buildPersonalMixes(
            seedArtistNames: seeds.isEmpty ? ["Daft Punk", "Stromae", "Justice"] : seeds,
            knownKeys: known,
            hideExplicit: settings.hideExplicit
        )
        if !mixes.isEmpty { personalMixes = mixes }
    }

    public func performSearch(_ query: String) async {
        searchQuery = query
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            searchResult = UnifiedSearchResult()
            return
        }
        isSearching = true
        searchResult = await CatalogEngine.shared.searchUnified(query: clean, hideExplicit: settings.hideExplicit)
        isSearching = false
    }

    // MARK: - Flow Infinite Mode
    public func launchFlow(mood: FlowMood) async {
        activeFlowMood = mood
        var tracks: [TrackItem] = []
        if mood == .myFlow {
            let seeds = collectSeedArtistNames()
            for name in seeds.prefix(3) {
                if let aid = await CatalogEngine.shared.findArtistId(named: name) {
                    tracks += await CatalogEngine.shared.fetchArtistRadio(artistId: aid, hideExplicit: settings.hideExplicit)
                }
            }
        }
        if tracks.isEmpty {
            tracks = await CatalogEngine.shared.fetchChartTracks(genreId: mood.genreId, hideExplicit: settings.hideExplicit)
        }
        let disliked = Set(stats.dislikedKeys)
        let clean = tracks.filter { !disliked.contains($0.matchKey) }.shuffled()
        if let first = clean.first {
            play(track: first, in: clean)
            showToast(mood.label(en: isEnglish))
        }
    }

    // MARK: - Playback & Balanced Anti-Clustered Smart Shuffle
    public func play(track: TrackItem, in list: [TrackItem]) {
        let base = list.isEmpty ? [track] : list
        unshuffledQueue = base
        if shuffleEnabled && base.count > 1 {
            queue = balancedShuffle(base, firstTrack: track)
            queueIndex = 0
        } else {
            queue = base
            queueIndex = base.firstIndex(where: { $0.id == track.id }) ?? 0
        }
        startPlaybackAt(index: queueIndex, crossfadeSec: 0)
    }

    public func toggleShuffle() {
        shuffleEnabled.toggle()
        if shuffleEnabled, queue.count > 1, let cur = currentTrack {
            queue = balancedShuffle(unshuffledQueue.isEmpty ? queue : unshuffledQueue, firstTrack: cur)
            queueIndex = 0
        } else if !shuffleEnabled, !unshuffledQueue.isEmpty, let cur = currentTrack {
            queue = unshuffledQueue
            queueIndex = queue.firstIndex(where: { $0.id == cur.id }) ?? 0
        }
    }

    public func cycleRepeat() {
        repeatMode = (repeatMode + 1) % 3
    }

    public func playNext(fromEnded: Bool = false, crossfade: Bool = false) {
        guard !queue.isEmpty else { return }
        if fromEnded && repeatMode == 2 {
            player.seek(to: 0)
            player.resume()
            return
        }
        let fadeSec = crossfade ? Double(settings.crossfadeSec > 0 ? settings.crossfadeSec : (settings.autoMixEnabled ? 4 : 0)) : 0
        if queueIndex + 1 < queue.count {
            startPlaybackAt(index: queueIndex + 1, crossfadeSec: fadeSec)
        } else if repeatMode == 1 || (shuffleEnabled && !fromEnded && queue.count > 1) {
            if shuffleEnabled {
                queue = balancedShuffle(unshuffledQueue.isEmpty ? queue : unshuffledQueue, firstTrack: nil)
            }
            startPlaybackAt(index: 0, crossfadeSec: fadeSec)
        }
    }

    public func playPrevious() {
        if player.currentTimeSec > 3.0 && currentTrack?.isLiveRadio != true {
            player.seek(to: 0)
            return
        }
        if queueIndex > 0 {
            startPlaybackAt(index: queueIndex - 1, crossfadeSec: 0)
        } else if repeatMode == 1 && !queue.isEmpty {
            startPlaybackAt(index: queue.count - 1, crossfadeSec: 0)
        }
    }

    private func startPlaybackAt(index: Int, crossfadeSec: Double) {
        guard queue.indices.contains(index) else { return }
        // Save resume for podcasts (>60s) & long tracks (>15 min)
        if let prev = currentTrack, !prev.isLiveRadio {
            let minThreshold: Double = prev.isPodcast ? 60.0 : 900.0
            if player.durationSec > minThreshold && player.currentTimeSec >= 10 && player.currentTimeSec < player.durationSec * 0.95 {
                resumePositions[prev.matchKey] = player.currentTimeSec
            }
        }

        queueIndex = index
        let track = queue[index]
        currentTrack = track
        syncedLyrics = []
        plainLyrics = ""
        canvasVideoUrl = nil
        playbackToken += 1
        let myToken = playbackToken
        player.isLoading = true
        bleJam.broadcastHostState()

        Task {
            // 1. Check Smart Offline Cache first
            let localCached = SmartOfflineCache.shared.cachedFile(for: track)
            var resolvedUrl: URL? = localCached
            var videoId: String? = nil

            if resolvedUrl == nil {
                guard !settings.offlineMode else {
                    player.isLoading = false
                    showToast(isEnglish ? "Track unavailable offline" : "Titre indisponible hors ligne")
                    return
                }
                if let res = await CatalogEngine.shared.resolveAudioStream(for: track) {
                    resolvedUrl = res.url
                    videoId = res.videoId
                }
            }

            guard myToken == self.playbackToken, let playUrl = resolvedUrl else {
                if myToken == self.playbackToken { player.isLoading = false }
                return
            }

            let savedResume = resumePositions[track.matchKey] ?? 0
            player.play(track: track, url: playUrl, resumeSec: savedResume, crossfadeInSec: crossfadeSec)
            recordListeningStat(for: track)
            bleJam.broadcastHostState()

            // Background: Smart Intro Skip
            if settings.introSkipEnabled && savedResume < 1 && !track.isLiveRadio && !track.isPodcast, let vid = videoId {
                if let skipMs = await SmartIntroSkipEngine.fetchSkipTargetMs(videoId: vid, title: track.title, durationSec: track.durationSec, mode: settings.introSkipMode),
                   myToken == self.playbackToken,
                   player.currentTimeSec < Double(skipMs) / 1000.0 - 0.5 {
                    player.seek(to: Double(skipMs) / 1000.0)
                    showToast("Intro ignorée (+\(skipMs / 1000) s)")
                }
            }

            // Background: AutoMix BPM computation for next track
            if settings.autoMixEnabled && !track.isLiveRadio && !track.isPodcast && queueIndex + 1 < queue.count {
                let nextTr = queue[queueIndex + 1]
                if !nextTr.isLiveRadio && !nextTr.isPodcast {
                    async let outBpm = CatalogEngine.shared.fetchTrackBpm(track)
                    async let inBpm = CatalogEngine.shared.fetchTrackBpm(nextTr)
                    let (b1, b2) = await (outBpm, inBpm)
                    if let plan = AutoMixEngine.computePlan(
                        outgoingBpm: b1,
                        incomingBpm: b2,
                        outgoingDurationMs: track.durationSec * 1000,
                        incomingDurationMs: nextTr.durationSec * 1000,
                        baseCrossfadeSec: settings.crossfadeSec
                    ), myToken == self.playbackToken {
                        player.setCrossfadeSec(max(2, min(8, plan.crossfadeMs / 1000)))
                    }
                }
            }

            // Background: Lyrics fetch
            if !track.isLiveRadio && !track.isPodcast {
                let lyr = await CatalogEngine.shared.fetchLyrics(artist: track.artist, title: track.title, durationSec: track.durationSec)
                if myToken == self.playbackToken {
                    self.syncedLyrics = lyr.synced
                    self.plainLyrics = lyr.plain
                }
            }

            // Background: Portrait Video Canvas fetch
            if settings.canvasVideoEnabled && !track.isLiveRadio && !track.isPodcast {
                let cUrl = await MultiSourceStreamResolver.shared.resolveCanvasVideoUrl(for: track)
                if myToken == self.playbackToken {
                    self.canvasVideoUrl = cUrl
                }
            }

            // Background: Smart Offline auto-caching
            if localCached == nil && settings.smartOfflineBudgetMb > 0 && !track.isLiveRadio {
                _ = await SmartOfflineCache.shared.downloadToCache(track: track, remoteUrl: playUrl)
            }
        }
    }

    public func downloadTrackOffline(_ track: TrackItem) {
        Task {
            guard let res = await CatalogEngine.shared.resolveAudioStream(for: track) else { return }
            if await SmartOfflineCache.shared.downloadToCache(track: track, remoteUrl: res.url) != nil {
                showToast(isEnglish ? "Saved for offline listening" : "Enregistré hors ligne")
            }
        }
    }

    private func balancedShuffle(_ list: [TrackItem], firstTrack: TrackItem?) -> [TrackItem] {
        var remaining = list
        var result: [TrackItem] = []
        if let first = firstTrack, let idx = remaining.firstIndex(where: { $0.id == first.id }) {
            result.append(remaining.remove(at: idx))
        }
        remaining.shuffle()
        while !remaining.isEmpty {
            let lastArtist = result.last?.artist.lowercased() ?? ""
            if let pick = remaining.firstIndex(where: { $0.artist.lowercased() != lastArtist }) {
                result.append(remaining.remove(at: pick))
            } else {
                result.append(remaining.removeFirst())
            }
        }
        return result
    }

    // MARK: - Playlists, Favorites, Followed Artists, Radios & Podcasts
    public func isFavorite(_ track: TrackItem) -> Bool {
        playlists.first(where: { $0.isFavorites })?.tracks.contains(where: { $0.matchKey == track.matchKey }) ?? false
    }

    public func toggleFavorite(_ track: TrackItem) {
        guard let idx = playlists.firstIndex(where: { $0.isFavorites }) else { return }
        if let tIdx = playlists[idx].tracks.firstIndex(where: { $0.matchKey == track.matchKey }) {
            playlists[idx].tracks.remove(at: tIdx)
        } else {
            playlists[idx].tracks.insert(track, at: 0)
        }
        savePersistedState()
    }

    public func createPlaylist(name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        playlists.append(UserPlaylist(name: clean))
        savePersistedState()
    }

    public func deletePlaylist(id: String) {
        playlists.removeAll { $0.id == id && !$0.isFavorites }
        settings.excludedTastePlaylistIds.removeAll { $0 == id }
        savePersistedState()
    }

    public func addTrack(_ track: TrackItem, toPlaylist id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        if !playlists[idx].tracks.contains(where: { $0.matchKey == track.matchKey }) {
            playlists[idx].tracks.append(track)
            savePersistedState()
            showToast("Ajouté à \(playlists[idx].name)")
        }
    }

    public func removeTrack(matchKey: String, fromPlaylist id: String) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[idx].tracks.removeAll { $0.matchKey == matchKey }
        savePersistedState()
    }

    public func toggleExcludeFromTaste(playlistId: String) {
        if let i = settings.excludedTastePlaylistIds.firstIndex(of: playlistId) {
            settings.excludedTastePlaylistIds.remove(at: i)
            showToast(isEnglish ? "Included in taste profile" : "Incluse dans votre profil de goûts")
        } else {
            settings.excludedTastePlaylistIds.append(playlistId)
            showToast(isEnglish ? "Excluded from taste profile" : "Exclue de votre profil de goûts")
        }
        savePersistedState()
    }

    public func isFollowingArtist(id: String, name: String) -> Bool {
        followedArtists.contains { (!id.isEmpty && $0.id == id) || $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    public func toggleFollowArtist(_ artist: ArtistSummary) {
        if let idx = followedArtists.firstIndex(where: { (!artist.id.isEmpty && $0.id == artist.id) || $0.name.caseInsensitiveCompare(artist.name) == .orderedSame }) {
            followedArtists.remove(at: idx)
            showToast("Vous ne suivez plus \(artist.name)")
        } else {
            followedArtists.insert(FollowedArtist(id: artist.id, name: artist.name, pictureUrl: artist.pictureUrl, followedAt: Date().timeIntervalSince1970), at: 0)
            showToast("Vous suivez \(artist.name)")
        }
        savePersistedState()
    }

    public func toggleFavoriteRadio(_ station: RadioStation) {
        if let idx = favoriteRadios.firstIndex(where: { $0.id == station.id }) {
            favoriteRadios.remove(at: idx)
        } else {
            favoriteRadios.insert(station, at: 0)
        }
        savePersistedState()
    }

    public func toggleSubscribePodcast(_ show: PodcastShow) {
        if let idx = podcastSubs.firstIndex(where: { $0.id == show.id }) {
            podcastSubs.remove(at: idx)
        } else {
            podcastSubs.insert(show, at: 0)
        }
        savePersistedState()
    }

    public func updateSettings(_ block: (inout AppSettings) -> Void) {
        block(&settings)
        SmartOfflineCache.shared.setBudgetMb(settings.smartOfflineBudgetMb)
        player.setPlaybackSpeed(settings.playbackSpeed)
        player.setCrossfadeSec(settings.crossfadeSec)
        savePersistedState()
    }

    public func applyActiveRouteProfile(routeKey: String, routeName: String) {
        let profile = settings.audioDeviceProfiles[routeKey]
            ?? AudioDeviceProfile(deviceKey: routeKey, deviceName: routeName)
        player.applyAudioProfile(profile)
    }

    public func updateActiveAudioProfile(_ mutate: (inout AudioDeviceProfile) -> Void) {
        let key = player.activeRouteKey
        var prof = settings.audioDeviceProfiles[key]
            ?? AudioDeviceProfile(deviceKey: key, deviceName: player.activeRouteName)
        mutate(&prof)
        settings.audioDeviceProfiles[key] = prof
        player.applyAudioProfile(prof)
        savePersistedState()
    }

    public func importExternalPlaylist(name: String, tracks: [TrackItem]) {
        guard !tracks.isEmpty else { return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        playlists.append(UserPlaylist(name: clean.isEmpty ? "Playlist importée" : clean, tracks: tracks))
        savePersistedState()
        showToast("Playlist importée (\(tracks.count) titres)")
        Task { await pushCloudAccountSilently() }
    }

    public func startFullJamHosting(sharedControls: Bool) {
        let host = settings.accountPseudo.isEmpty ? UIDevice.current.name : settings.accountPseudo
        bleJam.startHosting(hostName: host, sharedControls: sharedControls)
        wifiJam.start(shortCode: bleJam.hostShortCode)
    }

    public func stopFullJamHosting() {
        bleJam.stopHosting()
        wifiJam.stop()
    }

    public func createCloudAccount(pseudo: String, password: String) async -> Bool {
        guard let res = await CloudVaultSync.createAccount(pseudo: pseudo, password: password, playlists: playlists) else {
            return false
        }
        cloudSession = res.session
        lastRecoveryCode = res.recoveryCode
        settings.accountPseudo = res.session.pseudo
        savePersistedState()
        return true
    }

    public func syncCloudAccount(pseudo: String, password: String) async -> Bool {
        guard let synced = await CloudVaultSync.loginAndPull(pseudo: pseudo, password: password) else {
            return false
        }
        for pl in synced.playlists {
            if pl.isFavorites, let favIdx = playlists.firstIndex(where: { $0.isFavorites }) {
                var existing = Set(playlists[favIdx].tracks.map(\.matchKey))
                for t in pl.tracks where existing.insert(t.matchKey).inserted {
                    playlists[favIdx].tracks.append(t)
                }
            } else if !playlists.contains(where: { $0.name.caseInsensitiveCompare(pl.name) == .orderedSame }) {
                playlists.append(pl)
            }
        }
        cloudSession = synced.session
        settings.accountPseudo = synced.session.pseudo
        savePersistedState()
        return true
    }

    public func pushCloudAccountNow() async -> Bool {
        guard var sess = cloudSession else { return false }
        sess.rev += 1
        let ok = await CloudVaultSync.pushLibrary(session: sess, playlists: playlists)
        if ok {
            cloudSession = sess
            savePersistedState()
        }
        return ok
    }

    public func pushCloudAccountSilently() async {
        guard cloudSession != nil, !settings.offlineMode else { return }
        _ = await pushCloudAccountNow()
    }

    public func logoutCloudAccount() {
        cloudSession = nil
        lastRecoveryCode = nil
        settings.accountPseudo = ""
        savePersistedState()
    }

    // MARK: - Blind Test Isolated Audio Helper
    public func playBlindTestTrack(_ track: TrackItem) {
        if player.isPlaying { player.pause() }
        quizPlayer.pause()
        Task {
            guard let res = await CatalogEngine.shared.resolveAudioStream(for: track) else { return }
            let item = AVPlayerItem(url: res.url)
            quizPlayer.replaceCurrentItem(with: item)
            if track.durationSec > 45 {
                let start = CMTime(seconds: min(35, Double(track.durationSec) * 0.28), preferredTimescale: 600)
                await quizPlayer.seek(to: start)
            }
            quizPlayer.play()
        }
    }

    public func stopBlindTestAudio() {
        quizPlayer.pause()
        quizPlayer.replaceCurrentItem(with: nil)
    }

    // MARK: - BLE Nearby Jam Host RPC Bridge
    private func setupBleJamCallbacks() {
        bleJam.buildCompactHostState = { [weak self] in
            guard let self else { return [:] }
            var dict: [String: Any] = [
                "hostName": self.settings.accountPseudo.isEmpty ? UIDevice.current.name : self.settings.accountPseudo,
                "isPlaying": self.player.isPlaying,
                "sharedControls": self.bleJam.hostSharedControls,
                "guestCount": self.bleJam.hostGuests.count
            ]
            if let cur = self.currentTrack {
                dict["current"] = [
                    "id": cur.id, "title": cur.title, "artist": cur.artist,
                    "thumbnailUrl": cur.thumbnailUrl, "durationSec": cur.durationSec, "isCurrent": true
                ]
            }
            let upcoming = self.queue.dropFirst(max(0, self.queueIndex + 1)).prefix(12).map { tr -> [String: Any] in
                ["id": tr.id, "title": tr.title, "artist": tr.artist, "thumbnailUrl": tr.thumbnailUrl, "durationSec": tr.durationSec]
            }
            dict["queue"] = Array(upcoming)
            return dict
        }

        bleJam.onHostRpcCommand = { [weak self] obj in
            guard let self else { return ["ok": false] }
            let op = (obj["op"] as? String ?? "").lowercased()
            if op == "add", let td = obj["track"] as? [String: Any], let title = td["title"] as? String, !title.isEmpty {
                let track = TrackItem(
                    id: (td["id"] as? String) ?? UUID().uuidString,
                    title: title,
                    artist: (td["artist"] as? String) ?? "",
                    album: (td["album"] as? String) ?? "",
                    durationSec: td["durationSec"] as? Int ?? 0,
                    thumbnailUrl: (td["thumbnailUrl"] as? String) ?? "",
                    previewUrl: (td["previewUrl"] as? String) ?? "",
                    source: (td["source"] as? String) ?? "deezer",
                    directUrl: td["directUrl"] as? String
                )
                if self.queue.isEmpty {
                    self.play(track: track, in: [track])
                } else {
                    self.queue.insert(track, at: min(self.queueIndex + 1, self.queue.count))
                }
                self.showToast("Ajouté au Jam : \(track.title)")
            } else if op == "control", self.bleJam.hostSharedControls {
                let action = (obj["action"] as? String ?? "").lowercased()
                if action == "toggle" { self.player.togglePlayPause() }
                else if action == "next" { self.playNext() }
                else if action == "prev" { self.playPrevious() }
            }
            var resp = self.bleJam.buildCompactHostState?() ?? [:]
            resp["ok"] = true
            return resp
        }
        wifiJam.buildStateDict = bleJam.buildCompactHostState
        wifiJam.onRpcCommand = bleJam.onHostRpcCommand
    }

    // MARK: - Taste Profile & Stats
    private func collectSeedArtistNames() -> [String] {
        var names: [String] = []
        var seen = Set<String>()
        func add(_ raw: String) {
            let c = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !c.isEmpty && seen.insert(c.lowercased()).inserted { names.append(c) }
        }
        for f in followedArtists.prefix(6) { add(f.name) }
        for (a, _) in stats.artistPlays.sorted(by: { $0.value > $1.value }).prefix(6) { add(a) }
        let allowed = ContentFilterPolicy.filterSeedTracks(playlists: playlists, excludedIds: Set(settings.excludedTastePlaylistIds))
        for t in allowed.prefix(20) { add(t.artist) }
        return Array(names.prefix(12))
    }

    private func recordListeningStat(for track: TrackItem) {
        stats.totalPlays += 1
        stats.totalListeningSec += max(30, min(track.durationSec > 0 ? track.durationSec : 180, 600))
        if !track.artist.isEmpty && !track.isLiveRadio {
            stats.artistPlays[track.artist, default: 0] += 1
            stats.trackPlays["\(track.artist)::\(track.title)", default: 0] += 1
        }
        stats.recentTracks.removeAll { $0.matchKey == track.matchKey }
        stats.recentTracks.insert(track, at: 0)
        if stats.recentTracks.count > 25 { stats.recentTracks = Array(stats.recentTracks.prefix(25)) }
        savePersistedState()
    }

    // MARK: - Persistence
    private struct PersistedBundle: Codable {
        var settings: AppSettings
        var playlists: [UserPlaylist]
        var followedArtists: [FollowedArtist]
        var favoriteRadios: [RadioStation]
        var podcastSubs: [PodcastShow]
        var stats: ListeningStats
        var cloudSession: CloudSessionCredentials?
    }

    private func savePersistedState() {
        let bundle = PersistedBundle(
            settings: settings,
            playlists: playlists,
            followedArtists: followedArtists,
            favoriteRadios: favoriteRadios,
            podcastSubs: podcastSubs,
            stats: stats,
            cloudSession: cloudSession
        )
        let url = storeDir.appendingPathComponent("marvin_state_v15.json")
        if let data = try? JSONEncoder().encode(bundle) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func loadPersistedState() {
        let url = storeDir.appendingPathComponent("marvin_state_v15.json")
        guard let data = try? Data(contentsOf: url),
              let bundle = try? JSONDecoder().decode(PersistedBundle.self, from: data) else { return }
        settings = bundle.settings
        playlists = bundle.playlists
        followedArtists = bundle.followedArtists
        favoriteRadios = bundle.favoriteRadios
        podcastSubs = bundle.podcastSubs
        stats = bundle.stats
        cloudSession = bundle.cloudSession
    }
}
