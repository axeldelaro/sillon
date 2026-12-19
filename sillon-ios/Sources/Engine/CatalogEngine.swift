import Foundation

// MARK: - Content Filter Policy
public enum ContentFilterPolicy {
    public static func isBlockedByExplicitFilter(_ track: TrackItem, hideExplicit: Bool) -> Bool {
        guard hideExplicit else { return false }
        if track.isLiveRadio || track.isPodcast { return false }
        return track.explicit
    }

    public static func filterTracks(_ tracks: [TrackItem], hideExplicit: Bool) -> [TrackItem] {
        guard hideExplicit else { return tracks }
        return tracks.filter { !isBlockedByExplicitFilter($0, hideExplicit: true) }
    }

    public static func filterSeedTracks(playlists: [UserPlaylist], excludedIds: Set<String>) -> [TrackItem] {
        if excludedIds.isEmpty {
            var seen = Set<String>()
            return playlists.flatMap(\.tracks).filter { seen.insert($0.matchKey).inserted }
        }
        var included: [TrackItem] = []
        var includedKeys = Set<String>()
        var excludedOnly = Set<String>()
        for pl in playlists {
            if excludedIds.contains(pl.id) {
                for t in pl.tracks { excludedOnly.insert(t.matchKey) }
            } else {
                for t in pl.tracks where includedKeys.insert(t.matchKey).inserted {
                    included.append(t)
                }
            }
        }
        excludedOnly.subtract(includedKeys)
        return included.filter { !excludedOnly.contains($0.matchKey) }
    }
}

// MARK: - AutoMix BPM Engine
public struct AutoMixPlan: Equatable {
    public let crossfadeMs: Int
    public let outgoingBpm: Double
    public let incomingBpm: Double
    public let tempoMatched: Bool
    public let speedRatio: Double
}

public enum AutoMixEngine {
    public static func computePlan(outgoingBpm: Double, incomingBpm: Double, outgoingDurationMs: Int, incomingDurationMs: Int, baseCrossfadeSec: Int) -> AutoMixPlan? {
        guard outgoingDurationMs >= 45_000 else { return nil }
        if incomingDurationMs > 0 && incomingDurationMs < 45_000 { return nil }
        let hasBoth = (55.0...210.0).contains(outgoingBpm) && (55.0...210.0).contains(incomingBpm)
        let rawFade: Int
        let matched: Bool
        let ratio: Double
        if hasBoth {
            let candidates = [incomingBpm / outgoingBpm, (incomingBpm * 2.0) / outgoingBpm, (incomingBpm / 2.0) / outgoingBpm]
            let best = candidates.min(by: { abs($0 - 1.0) < abs($1 - 1.0) }) ?? 1.0
            if abs(best - 1.0) <= 0.08 {
                let effIn = best == candidates[1] ? incomingBpm * 2.0 : (best == candidates[2] ? incomingBpm / 2.0 : incomingBpm)
                let avg = (outgoingBpm + effIn) / 2.0
                let beatMs = max(250, Int(60_000.0 / avg))
                rawFade = min(8_000, max(3_200, beatMs * 8))
                ratio = min(1.04, max(0.96, 1.0 / best))
                matched = true
            } else {
                rawFade = min(6_500, max(3_000, max(baseCrossfadeSec * 1_000, 4_000)))
                ratio = 1.0
                matched = false
            }
        } else {
            rawFade = min(6_500, max(3_000, max(baseCrossfadeSec * 1_000, 4_000)))
            ratio = 1.0
            matched = false
        }
        let maxAllowed = max(2_000, Int(Double(outgoingDurationMs) * 0.15))
        let fade = min(maxAllowed, max(2_000, rawFade))
        return AutoMixPlan(crossfadeMs: fade, outgoingBpm: outgoingBpm, incomingBpm: incomingBpm, tempoMatched: matched, speedRatio: ratio)
    }
}

// MARK: - Blind Test Engine
public struct BlindTestRound: Identifiable {
    public let id = UUID()
    public let index: Int
    public let answerTrack: TrackItem
    public let choices: [TrackItem]
    public let correctChoiceIndex: Int
}

public enum BlindTestEngine {
    public static func buildRounds(pool: [TrackItem], roundCount: Int = 10) -> [BlindTestRound] {
        var seen = Set<String>()
        let eligible = pool.filter { !$0.isLiveRadio && !$0.isPodcast && !$0.title.isEmpty && !$0.artist.isEmpty && seen.insert($0.matchKey).inserted }
        guard eligible.count >= 4 else { return [] }
        let answers = Array(eligible.shuffled().prefix(min(max(1, roundCount), eligible.count)))
        return answers.enumerated().map { idx, ans in
            let distractors = Array(eligible.filter { $0.matchKey != ans.matchKey }.shuffled().prefix(3))
            let choices = (distractors + [ans]).shuffled()
            let correctIdx = choices.firstIndex(where: { $0.matchKey == ans.matchKey }) ?? 0
            return BlindTestRound(index: idx, answerTrack: ans, choices: choices, correctChoiceIndex: correctIdx)
        }
    }

    public static func computePoints(correct: Bool, elapsedMs: Int, durationMs: Int = 12_000, streakBefore: Int = 0) -> Int {
        guard correct else { return 0 }
        let ratio = max(0.0, min(1.0, 1.0 - (Double(max(0, elapsedMs)) / Double(max(1_000, durationMs)))))
        let speedBonus = Int((ratio * 100.0).rounded())
        let streakBonus = min(5, max(0, streakBefore)) * 10
        return 100 + speedBonus + streakBonus
    }
}

// MARK: - Smart Intro Skip Engine
public enum SmartIntroSkipEngine {
    private static let protectedKeywords = [
        "intro", "interlude", "skit", "outro", "prologue", "prelude", "ouverture",
        "ambient", "silence", "asmr", "rain", "pluie", "ocean", "white noise",
        "meditation", "méditation", "sleep", "sommeil", "nocturne", "adagio", "largo", "lullaby", "berceuse", "classical", "symphon", "sonata", "sonate"
    ]

    public static func isProtected(title: String, durationSec: Int) -> Bool {
        if durationSec > 0 && durationSec < 45 { return true }
        let low = title.lowercased()
        return protectedKeywords.contains(where: { low.range(of: "\\b\($0)\\b", options: .regularExpression) != nil })
    }

    public static func fetchSkipTargetMs(videoId: String, title: String, durationSec: Int, mode: IntroSkipMode) async -> Int? {
        guard !videoId.isEmpty, !isProtected(title: title, durationSec: durationSec) else { return nil }
        guard let url = URL(string: "https://sponsor.ajay.app/api/skipSegments?videoID=\(videoId)&categories=%5B%22music_offtopic%22,%22intro%22%5D"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        let maxSec = durationSec > 0 ? min(Double(durationSec) * 0.40, 95.0) : 95.0
        for seg in arr {
            let cat = (seg["category"] as? String ?? "").lowercased()
            guard let pair = seg["segment"] as? [Double], pair.count >= 2 else { continue }
            let start = pair[0], end = pair[1]
            let votes = seg["votes"] as? Int ?? 0
            let locked = (seg["locked"] as? Int ?? 0) == 1
            guard votes >= 0, start <= 5.0, end >= 2.2, end <= maxSec else { continue }
            if cat == "music_offtopic" {
                let target = max(0, Int(end * 1000.0) - 180)
                if target >= 1_800 { return target }
            } else if cat == "intro" && mode != .conservative && (locked || (mode == .aggressive && votes >= 1)) {
                let target = max(0, Int(end * 1000.0) - 180)
                if target >= 1_800 { return target }
            }
        }
        return nil
    }
}

// MARK: - Unified Catalog, Lyrics & Native Full-Audio Stream Resolver
public struct UnifiedSearchResult {
    public var tracks: [TrackItem] = []
    public var artists: [ArtistSummary] = []
    public var albums: [AlbumSummary] = []
}

public actor CatalogEngine {
    public static let shared = CatalogEngine()

    private var streamCache: [String: (url: URL, videoId: String?, expires: Date)] = [:]
    private var bpmCache: [String: Double] = [:]

    // MARK: Deezer Search & Discovery
    public func searchUnified(query: String, hideExplicit: Bool) async -> UnifiedSearchResult {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let enc = clean.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return UnifiedSearchResult()
        }
        async let tracksReq = fetchDeezerTracks("https://api.deezer.com/search/track?q=\(enc)&limit=30")
        async let artistsReq = fetchDeezerArtists("https://api.deezer.com/search/artist?q=\(enc)&limit=12")
        async let albumsReq = fetchDeezerAlbums("https://api.deezer.com/search/album?q=\(enc)&limit=12")
        let (tr, ar, al) = await (tracksReq, artistsReq, albumsReq)
        return UnifiedSearchResult(
            tracks: ContentFilterPolicy.filterTracks(tr, hideExplicit: hideExplicit),
            artists: ar,
            albums: al
        )
    }

    public func fetchChartTracks(genreId: Int = 0, hideExplicit: Bool = false) async -> [TrackItem] {
        let tr = await fetchDeezerTracks("https://api.deezer.com/chart/\(genreId)/tracks?limit=30")
        return ContentFilterPolicy.filterTracks(tr, hideExplicit: hideExplicit)
    }

    public func fetchArtistProfile(artistId: String) async -> ArtistProfile? {
        guard let metaUrl = URL(string: "https://api.deezer.com/artist/\(artistId)"),
              let (mdata, _) = try? await URLSession.shared.data(from: metaUrl),
              let mjson = try? JSONSerialization.jsonObject(with: mdata) as? [String: Any],
              let name = mjson["name"] as? String else { return nil }

        let art = ArtistSummary(
            id: artistId,
            name: name,
            pictureUrl: (mjson["picture_big"] as? String) ?? (mjson["picture_medium"] as? String) ?? "",
            fanCount: mjson["nb_fan"] as? Int ?? 0
        )
        async let top = fetchDeezerTracks("https://api.deezer.com/artist/\(artistId)/top?limit=25")
        async let alb = fetchDeezerAlbums("https://api.deezer.com/artist/\(artistId)/albums?limit=20", fallbackArtist: name)
        async let rel = fetchDeezerArtists("https://api.deezer.com/artist/\(artistId)/related?limit=12")
        let (t, a, r) = await (top, alb, rel)
        return ArtistProfile(artist: art, topTracks: t, albums: a, relatedArtists: r)
    }

    public func fetchAlbumTracks(albumId: String, fallbackCover: String = "") async -> [TrackItem] {
        guard let url = URL(string: "https://api.deezer.com/album/\(albumId)"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let albumTitle = root["title"] as? String ?? ""
        let cover = (root["cover_big"] as? String) ?? (root["cover_medium"] as? String) ?? fallbackCover
        let rawTracks = ((root["tracks"] as? [String: Any])?["data"] as? [[String: Any]]) ?? []
        return rawTracks.compactMap { parseDeezerTrack($0, fallbackAlbum: albumTitle, fallbackCover: cover) }
    }

    public func fetchArtistRadio(artistId: String, hideExplicit: Bool) async -> [TrackItem] {
        let tr = await fetchDeezerTracks("https://api.deezer.com/artist/\(artistId)/radio?limit=25")
        return ContentFilterPolicy.filterTracks(tr, hideExplicit: hideExplicit)
    }

    public func findArtistId(named name: String) async -> String? {
        guard let enc = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        let artists = await fetchDeezerArtists("https://api.deezer.com/search/artist?q=\(enc)&limit=1")
        return artists.first?.id
    }

    public func fetchTrackBpm(_ track: TrackItem) async -> Double {
        let key = track.matchKey
        if let hit = bpmCache[key] { return hit }
        var dzId = track.id.hasPrefix("dz_") ? String(track.id.dropFirst(3)) : ""
        if dzId.isEmpty, let enc = "\(track.artist) \(track.title)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            let found = await fetchDeezerTracks("https://api.deezer.com/search/track?q=\(enc)&limit=1")
            if let first = found.first, first.id.hasPrefix("dz_") { dzId = String(first.id.dropFirst(3)) }
        }
        guard !dzId.isEmpty, let url = URL(string: "https://api.deezer.com/track/\(dzId)"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let bpm = obj["bpm"] as? Double, (55.0...210.0).contains(bpm) else {
            bpmCache[key] = 0
            return 0
        }
        bpmCache[key] = bpm
        return bpm
    }

    public func fetchSuggestionsForPlaylist(_ tracks: [TrackItem], hideExplicit: Bool, pageSeed: Int) async -> [TrackItem] {
        let existingKeys = Set(tracks.map(\.matchKey))
        var seeds: [TrackItem] = []
        var seenArtists = Set<String>()
        for t in tracks where !t.artist.isEmpty && seenArtists.insert(t.artist.lowercased()).inserted {
            seeds.append(t)
        }
        var candidates: [TrackItem] = []
        if seeds.isEmpty {
            candidates = await fetchChartTracks(genreId: 0, hideExplicit: hideExplicit)
        } else {
            let shift = seeds.count > 1 ? (pageSeed % seeds.count) : 0
            let rotated = Array(seeds[shift...] + seeds[..<shift]).prefix(3)
            for s in rotated {
                let aid: String?
                if let existing = s.artistId, !existing.isEmpty {
                    aid = existing
                } else {
                    aid = await findArtistId(named: s.artist)
                }
                if let aid {
                    candidates += await fetchArtistRadio(artistId: aid, hideExplicit: hideExplicit)
                }
            }
        }
        var seen = existingKeys
        var artistCounts: [String: Int] = [:]
        var out: [TrackItem] = []
        for tr in ContentFilterPolicy.filterTracks(candidates, hideExplicit: hideExplicit) {
            if out.count >= 8 { break }
            guard !tr.isLiveRadio && !tr.isPodcast else { continue }
            guard seen.insert(tr.matchKey).inserted else { continue }
            let akey = tr.artist.lowercased()
            if (artistCounts[akey] ?? 0) >= 2 { continue }
            artistCounts[akey] = (artistCounts[akey] ?? 0) + 1
            out.append(tr)
        }
        return out
    }

    public func buildPersonalMixes(seedArtistNames: [String], knownKeys: Set<String>, hideExplicit: Bool) async -> [PersonalMix] {
        let cleanSeeds = Array(Set(seedArtistNames.filter { !$0.isEmpty })).prefix(6)
        var profiles: [ArtistProfile] = []
        for name in cleanSeeds {
            if let aid = await findArtistId(named: name), let prof = await fetchArtistProfile(artistId: aid) {
                profiles.append(prof)
            }
        }
        guard !profiles.isEmpty else { return [] }
        var mixes: [PersonalMix] = []

        // 1. Radar des Sorties
        let albums = profiles.flatMap { $0.albums.prefix(3) }.sorted { $0.releaseDate > $1.releaseDate }
        var radar: [TrackItem] = []
        for alb in albums.prefix(6) {
            let tr = await fetchAlbumTracks(albumId: alb.id, fallbackCover: alb.coverUrl)
            radar += tr.prefix(2)
        }
        radar = ContentFilterPolicy.filterTracks(radar, hideExplicit: hideExplicit)
        if !radar.isEmpty {
            mixes.append(PersonalMix(id: "mix_radar", title: "Radar des Sorties", subtitle: "Derniers singles & albums de vos artistes", badge: "SORTIES", accentHex: 0xF25C6E, tracks: Array(radar.prefix(20))))
        }

        // 2. Découverte de la semaine
        let related = profiles.flatMap { $0.relatedArtists.prefix(2) }.prefix(6)
        var dw: [TrackItem] = []
        for r in related {
            let top = await fetchDeezerTracks("https://api.deezer.com/artist/\(r.id)/top?limit=5")
            dw += top.filter { !knownKeys.contains($0.matchKey) }
        }
        dw = ContentFilterPolicy.filterTracks(dw.shuffled(), hideExplicit: hideExplicit)
        if !dw.isEmpty {
            mixes.append(PersonalMix(id: "mix_weekly", title: "Découverte de la semaine", subtitle: "Inédits sélectionnés pour vous", badge: "HEBDO", accentHex: 0x4F9FFF, tracks: Array(dw.prefix(20))))
        }

        // 3. Daily Mix 1..3
        let accents: [UInt32] = [0xE8A849, 0x28D984, 0xA478FF]
        for (idx, p) in profiles.prefix(3).enumerated() {
            let mixTracks = ContentFilterPolicy.filterTracks(p.topTracks, hideExplicit: hideExplicit)
            if !mixTracks.isEmpty {
                mixes.append(PersonalMix(id: "mix_daily_\(idx + 1)", title: "Daily Mix \(idx + 1)", subtitle: p.artist.name, badge: "MIX \(idx + 1)", accentHex: accents[idx], tracks: Array(mixTracks.prefix(20))))
            }
        }
        return mixes
    }

    // MARK: LRCLIB Synced Lyrics
    public func fetchLyrics(artist: String, title: String, durationSec: Int) async -> (synced: [LyricLine], plain: String) {
        var comps = URLComponents(string: "https://lrclib.net/api/get")
        comps?.queryItems = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "duration", value: durationSec > 0 ? String(durationSec) : nil)
        ]
        guard let url = comps?.url,
              let (data, resp) = try? await URLSession.shared.data(from: url),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ([], "")
        }
        let syncedRaw = obj["syncedLyrics"] as? String ?? ""
        let plain = obj["plainLyrics"] as? String ?? ""
        return (parseLrc(syncedRaw), plain)
    }

    private func parseLrc(_ lrc: String) -> [LyricLine] {
        guard !lrc.isEmpty else { return [] }
        let regex = try? NSRegularExpression(pattern: #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)"#)
        var out: [LyricLine] = []
        for line in lrc.components(separatedBy: .newlines) {
            let ns = line as NSString
            guard let m = regex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let minVal = Int(ns.substring(with: m.range(at: 1))) ?? 0
            let secVal = Int(ns.substring(with: m.range(at: 2))) ?? 0
            let fracRaw = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : "0"
            let msVal = fracRaw.count == 2 ? (Int(fracRaw) ?? 0) * 10 : (Int(fracRaw) ?? 0)
            let txt = ns.substring(with: m.range(at: 4)).trimmingCharacters(in: .whitespaces)
            if !txt.isEmpty {
                out.append(LyricLine(timeMs: minVal * 60_000 + secVal * 1_000 + msVal, text: txt))
            }
        }
        return out.sorted { $0.timeMs < $1.timeMs }
    }

    // MARK: Native Full-Audio Stream Resolution (InnerTube IOS + ANDROID_VR -> Preview Fallback)
    public func resolveAudioStream(for track: TrackItem) async -> (url: URL, videoId: String?)? {
        if (track.isLiveRadio || track.isPodcast), let raw = track.directUrl, let u = URL(string: raw) {
            return (u, nil)
        }
        if let hit = streamCache[track.matchKey], hit.expires > Date() {
            return (hit.url, hit.videoId)
        }

        // 1. Resolve YouTube videoId via InnerTube search (IOS -> ANDROID_VR -> Piped fallback)
        let query = "\(track.artist) \(track.title) official audio"
        if let videoId = await searchInnerTubeVideoId(query: query, targetDuration: track.durationSec) {
            if let audioUrl = await resolveInnerTubeAudioUrl(videoId: videoId) {
                streamCache[track.matchKey] = (audioUrl, videoId, Date().addingTimeInterval(900))
                return (audioUrl, videoId)
            }
            if let pipedUrl = await MultiSourceStreamResolver.shared.resolvePipedFallbackAudio(videoId: videoId) {
                streamCache[track.matchKey] = (pipedUrl, videoId, Date().addingTimeInterval(900))
                return (pipedUrl, videoId)
            }
        }

        // 2. Full-length native SoundCloud v2 audio (progressive MP3 / HLS AAC, skips 30s Go+ snips)
        if let scUrl = await MultiSourceStreamResolver.shared.resolveSoundCloudFullAudio(
            artist: track.artist,
            title: track.title,
            targetDurationSec: track.durationSec
        ) {
            streamCache[track.matchKey] = (scUrl, nil, Date().addingTimeInterval(900))
            return (scUrl, nil)
        }

        // 3. Last-resort fallback to Deezer preview ONLY if all full-length sources fail
        if !track.previewUrl.isEmpty, let u = URL(string: track.previewUrl) {
            return (u, nil)
        }
        return nil
    }

    private func searchInnerTubeVideoId(query: String, targetDuration: Int) async -> String? {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false") else { return nil }
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20250101.00.00",
                    "hl": "fr",
                    "gl": "FR"
                ]
            ],
            "query": query
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let raw = String(data: data, encoding: .utf8) else { return nil }
        let regex = try? NSRegularExpression(pattern: #""videoId":"([A-Za-z0-9_-]{11})""#)
        let ns = raw as NSString
        if let m = regex?.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)) {
            return ns.substring(with: m.range(at: 1))
        }
        return nil
    }

    private func resolveInnerTubeAudioUrl(videoId: String) async -> URL? {
        let clients: [(String, String, String)] = [
            ("IOS", "20.10.4", "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3 like Mac OS X;)"),
            ("ANDROID_VR", "1.60.19", "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip")
        ]
        for (clientName, clientVer, ua) in clients {
            guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else { continue }
            let body: [String: Any] = [
                "context": [
                    "client": [
                        "clientName": clientName,
                        "clientVersion": clientVer,
                        "hl": "fr",
                        "gl": "FR"
                    ]
                ],
                "videoId": videoId,
                "contentCheckOk": true,
                "racyCheckOk": true
            ]
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (data, _) = try? await URLSession.shared.data(for: req),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let streaming = root["streamingData"] as? [String: Any] else { continue }
            let adaptive = (streaming["adaptiveFormats"] as? [[String: Any]]) ?? []
            let audioOnly = adaptive.filter { (($0["mimeType"] as? String) ?? "").hasPrefix("audio/mp4") && ($0["url"] as? String) != nil }
                .sorted { ($0["bitrate"] as? Int ?? 0) > ($1["bitrate"] as? Int ?? 0) }
            if let bestStr = audioOnly.first?["url"] as? String, let bestUrl = URL(string: bestStr) {
                return bestUrl
            }
            if let hlsStr = streaming["hlsManifestUrl"] as? String, let hlsUrl = URL(string: hlsStr) {
                return hlsUrl
            }
        }
        return nil
    }

    // MARK: Deezer Helpers
    private func fetchDeezerTracks(_ urlStr: String) async -> [TrackItem] {
        guard let url = URL(string: urlStr),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["data"] as? [[String: Any]] else { return [] }
        return arr.compactMap { parseDeezerTrack($0) }
    }

    private func fetchDeezerArtists(_ urlStr: String) async -> [ArtistSummary] {
        guard let url = URL(string: urlStr),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["data"] as? [[String: Any]] else { return [] }
        return arr.compactMap { o in
            guard let id = o["id"] as? Int, let name = o["name"] as? String else { return nil }
            return ArtistSummary(
                id: String(id),
                name: name,
                pictureUrl: (o["picture_big"] as? String) ?? (o["picture_medium"] as? String) ?? "",
                fanCount: o["nb_fan"] as? Int ?? 0
            )
        }
    }

    private func fetchDeezerAlbums(_ urlStr: String, fallbackArtist: String = "") async -> [AlbumSummary] {
        guard let url = URL(string: urlStr),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["data"] as? [[String: Any]] else { return [] }
        return arr.compactMap { o in
            guard let id = o["id"] as? Int, let title = o["title"] as? String else { return nil }
            let artistName = ((o["artist"] as? [String: Any])?["name"] as? String) ?? fallbackArtist
            return AlbumSummary(
                id: String(id),
                title: title,
                artistName: artistName,
                coverUrl: (o["cover_big"] as? String) ?? (o["cover_medium"] as? String) ?? "",
                releaseDate: o["release_date"] as? String ?? "",
                recordType: o["record_type"] as? String ?? "album"
            )
        }
    }

    private func parseDeezerTrack(_ o: [String: Any], fallbackAlbum: String = "", fallbackCover: String = "") -> TrackItem? {
        guard let id = o["id"] as? Int, let title = o["title"] as? String, !title.isEmpty else { return nil }
        let artistObj = o["artist"] as? [String: Any]
        let artistName = (artistObj?["name"] as? String) ?? "Artiste inconnu"
        let artistId = (artistObj?["id"] as? Int).map(String.init)
        let albumObj = o["album"] as? [String: Any]
        let albumTitle = (albumObj?["title"] as? String) ?? fallbackAlbum
        let albumId = (albumObj?["id"] as? Int).map(String.init)
        let cover = (albumObj?["cover_big"] as? String) ?? (albumObj?["cover_medium"] as? String) ?? fallbackCover
        return TrackItem(
            id: "dz_\(id)",
            title: title,
            artist: artistName,
            artistId: artistId,
            album: albumTitle,
            albumId: albumId,
            durationSec: o["duration"] as? Int ?? 0,
            thumbnailUrl: cover,
            previewUrl: o["preview"] as? String ?? "",
            source: "deezer",
            explicit: o["explicit_lyrics"] as? Bool ?? false
        )
    }
}
