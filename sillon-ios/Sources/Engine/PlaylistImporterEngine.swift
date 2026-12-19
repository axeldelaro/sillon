import Foundation

public struct ImportedPlaylistResult {
    public let title: String
    public let tracks: [TrackItem]
    public let sourceLabel: String
}

/// Universal 100%-native iOS Playlist & Profile Importer (Deezer, Spotify, Apple Music, SoundCloud, YouTube).
public enum PlaylistImporterEngine {
    public static func importFromUrl(_ rawUrl: String) async -> ImportedPlaylistResult? {
        let cleaned = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: cleaned), let host = url.host?.lowercased() else { return nil }

        if host.contains("deezer") {
            return await importDeezer(cleaned)
        }
        if host.contains("spotify") {
            return await importSpotify(cleaned)
        }
        if host.contains("music.apple") {
            return await importAppleMusic(cleaned)
        }
        if host.contains("soundcloud") {
            let tracks = await MultiSourceStreamResolver.shared.resolveSoundCloudPageUrl(cleaned)
            return tracks.isEmpty ? nil : ImportedPlaylistResult(title: "Playlist importée", tracks: tracks, sourceLabel: "Externe")
        }
        if host.contains("youtube") || host.contains("youtu.be") {
            return await importYouTubePlaylist(cleaned)
        }
        return nil
    }

    // MARK: Deezer Public API (playlist, album, or user profile)
    private static func importDeezer(_ rawUrl: String) async -> ImportedPlaylistResult? {
        let resolvedUrl = await expandShortlinkIfNeeded(rawUrl)
        if let m = firstMatch(#"playlist/(\d+)"#, in: resolvedUrl) {
            return await fetchDeezerPlaylist(id: m)
        }
        if let m = firstMatch(#"album/(\d+)"#, in: resolvedUrl) {
            let tracks = await CatalogEngine.shared.fetchAlbumTracks(albumId: m)
            return tracks.isEmpty ? nil : ImportedPlaylistResult(title: "Album importé", tracks: tracks, sourceLabel: "Catalogue")
        }
        if let userId = firstMatch(#"profile/(\d+)"#, in: resolvedUrl) {
            guard let u = URL(string: "https://api.deezer.com/user/\(userId)/playlists?limit=15"),
                  let (data, _) = try? await URLSession.shared.data(from: u),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pls = root["data"] as? [[String: Any]] else { return nil }
            var allTracks: [TrackItem] = []
            for p in pls.prefix(5) {
                if let pid = p["id"] as? Int, let res = await fetchDeezerPlaylist(id: String(pid)) {
                    allTracks += res.tracks
                }
            }
            return allTracks.isEmpty ? nil : ImportedPlaylistResult(title: "Profil importé", tracks: allTracks, sourceLabel: "Profil")
        }
        return nil
    }

    private static func fetchDeezerPlaylist(id: String) async -> ImportedPlaylistResult? {
        guard let url = URL(string: "https://api.deezer.com/playlist/\(id)"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let title = (root["title"] as? String) ?? "Playlist"
        let rawTracks = ((root["tracks"] as? [String: Any])?["data"] as? [[String: Any]]) ?? []
        let tracks: [TrackItem] = rawTracks.compactMap { o in
            guard let tid = o["id"] as? Int, let tTitle = o["title"] as? String else { return nil }
            let artist = ((o["artist"] as? [String: Any])?["name"] as? String) ?? "Artiste"
            let albumObj = o["album"] as? [String: Any]
            let cover = (albumObj?["cover_big"] as? String) ?? (albumObj?["cover_medium"] as? String) ?? ""
            return TrackItem(
                id: "dz_\(tid)",
                title: tTitle,
                artist: artist,
                album: (albumObj?["title"] as? String) ?? "",
                durationSec: o["duration"] as? Int ?? 0,
                thumbnailUrl: cover,
                previewUrl: o["preview"] as? String ?? "",
                source: "deezer",
                explicit: o["explicit_lyrics"] as? Bool ?? false
            )
        }
        return tracks.isEmpty ? nil : ImportedPlaylistResult(title: title, tracks: tracks, sourceLabel: "Playlist")
    }

    // MARK: Spotify Embed JSON Extraction (Zero API key required)
    private static func importSpotify(_ rawUrl: String) async -> ImportedPlaylistResult? {
        let resolved = await expandShortlinkIfNeeded(rawUrl)
        let kind: String
        let itemId: String
        if let pid = firstMatch(#"playlist/([A-Za-z0-9]+)"#, in: resolved) {
            kind = "playlist"; itemId = pid
        } else if let aid = firstMatch(#"album/([A-Za-z0-9]+)"#, in: resolved) {
            kind = "album"; itemId = aid
        } else if let tid = firstMatch(#"track/([A-Za-z0-9]+)"#, in: resolved) {
            kind = "track"; itemId = tid
        } else {
            return nil
        }

        guard let embedUrl = URL(string: "https://open.spotify.com/embed/\(kind)/\(itemId)"),
              let (data, _) = try? await URLSession.shared.data(from: embedUrl),
              let html = String(data: data, encoding: .utf8) else { return nil }

        guard let nextJson = firstMatch(#"<script id="__NEXT_DATA__"[^>]*>(.*?)</script>"#, in: html),
              let jdata = nextJson.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jdata) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let stateObj = pageProps["state"] as? [String: Any],
              let dataObj = stateObj["data"] as? [String: Any],
              let entity = dataObj["entity"] as? [String: Any] else { return nil }

        let plTitle = (entity["name"] as? String) ?? (entity["title"] as? String) ?? "Playlist importée"
        let rawList = (entity["trackList"] as? [[String: Any]]) ?? []
        var tracks: [TrackItem] = []
        if rawList.isEmpty && kind == "track" {
            let tTitle = (entity["name"] as? String) ?? ""
            let artistsArr = (entity["artists"] as? [[String: Any]]) ?? []
            let artistName = artistsArr.compactMap { $0["name"] as? String }.joined(separator: ", ")
            if !tTitle.isEmpty {
                tracks.append(TrackItem(id: "sp_\(itemId)", title: tTitle, artist: artistName.isEmpty ? "Artiste" : artistName, source: "deezer"))
            }
        } else {
            for (idx, item) in rawList.enumerated() {
                let title = (item["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let subtitle = (item["subtitle"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let durSec = (item["duration"] as? Int ?? 0) / 1000
                guard !title.isEmpty else { continue }
                tracks.append(TrackItem(
                    id: "sp_\(itemId)_\(idx)",
                    title: title,
                    artist: subtitle.isEmpty ? "Artiste" : subtitle,
                    durationSec: durSec,
                    source: "deezer",
                    explicit: item["isExplicit"] as? Bool ?? false
                ))
            }
        }
        let hydrated = await hydrateTracksMetadata(tracks)
        return hydrated.isEmpty ? nil : ImportedPlaylistResult(title: plTitle, tracks: hydrated, sourceLabel: "Playlist")
    }

    // MARK: Apple Music Public HTML JSON-LD / Script Parsing
    private static func importAppleMusic(_ rawUrl: String) async -> ImportedPlaylistResult? {
        guard let url = URL(string: rawUrl) else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let html = String(data: data, encoding: .utf8) else { return nil }

        let title = firstMatch(#"<title>(.*?)</title>"#, in: html)?
            .replacingOccurrences(of: " - Apple Music", with: "")
            .replacingOccurrences(of: " sur Apple Music", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Playlist importée"

        var parsed: [TrackItem] = []
        let ldRegex = try? NSRegularExpression(pattern: #"<script[^>]*type="application/ld\+json"[^>]*>(.*?)</script>"#, options: [.dotMatchesLineSeparators])
        let ns = html as NSString
        let matches = ldRegex?.matches(in: html, range: NSRange(location: 0, length: ns.length)) ?? []
        for m in matches {
            let block = ns.substring(with: m.range(at: 1))
            guard let bdata = block.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: bdata) as? [String: Any],
                  let tracksArr = obj["track"] as? [[String: Any]] else { continue }
            for (idx, tr) in tracksArr.enumerated() {
                let name = (tr["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let byArtist = ((tr["byArtist"] as? [String: Any])?["name"] as? String)
                    ?? ((tr["byArtist"] as? [[String: Any]])?.first?["name"] as? String)
                    ?? ""
                if !name.isEmpty {
                    parsed.append(TrackItem(id: "am_\(idx)_\(abs(name.hashValue))", title: name, artist: byArtist.isEmpty ? "Artiste" : byArtist, source: "deezer"))
                }
            }
        }
        let hydrated = await hydrateTracksMetadata(parsed)
        return hydrated.isEmpty ? nil : ImportedPlaylistResult(title: title, tracks: hydrated, sourceLabel: "Playlist")
    }

    // MARK: YouTube / YouTube Music Playlist
    private static func importYouTubePlaylist(_ rawUrl: String) async -> ImportedPlaylistResult? {
        guard let listId = firstMatch(#"[?&]list=([A-Za-z0-9_-]+)"#, in: rawUrl),
              let url = URL(string: "https://www.youtube.com/playlist?list=\(listId)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let html = String(data: data, encoding: .utf8) else { return nil }

        let regex = try? NSRegularExpression(pattern: #""playlistVideoRenderer":\{"videoId":"([A-Za-z0-9_-]{11})".*?"title":\{"runs":\[\{"text":"([^"]+)"\}\]"#)
        let ns = html as NSString
        let matches = regex?.matches(in: html, range: NSRange(location: 0, length: ns.length)) ?? []
        var tracks: [TrackItem] = []
        var seen = Set<String>()
        for m in matches.prefix(50) {
            let vid = ns.substring(with: m.range(at: 1))
            guard seen.insert(vid).inserted else { continue }
            let rawTitle = ns.substring(with: m.range(at: 2)).replacingOccurrences(of: #"\u0026"#, with: "&")
            let parts = rawTitle.components(separatedBy: " - ")
            let artist = parts.count >= 2 ? parts[0].trimmingCharacters(in: .whitespaces) : "Artiste"
            let title = parts.count >= 2 ? parts.dropFirst().joined(separator: " - ").trimmingCharacters(in: .whitespaces) : rawTitle
            tracks.append(TrackItem(id: "ytm_\(vid)", title: title, artist: artist, thumbnailUrl: "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg", source: "youtube"))
        }
        return tracks.isEmpty ? nil : ImportedPlaylistResult(title: "Playlist importée", tracks: tracks, sourceLabel: "Playlist")
    }

    private static func hydrateTracksMetadata(_ tracks: [TrackItem]) async -> [TrackItem] {
        var out: [TrackItem] = []
        for tr in tracks.prefix(40) {
            if !tr.thumbnailUrl.isEmpty {
                out.append(tr)
                continue
            }
            let res = await CatalogEngine.shared.searchUnified(query: "\(tr.artist) \(tr.title)", hideExplicit: false)
            if let best = res.tracks.first {
                out.append(best)
            } else {
                out.append(tr)
            }
        }
        return out
    }

    private static func expandShortlinkIfNeeded(_ raw: String) async -> String {
        guard raw.contains("dzr.page.link") || raw.contains("spotify.link") || raw.contains("spoti.fi"),
              let u = URL(string: raw) else { return raw }
        var req = URLRequest(url: u)
        req.httpMethod = "HEAD"
        if let (_, resp) = try? await URLSession.shared.data(for: req), let finalUrl = resp.url?.absoluteString {
            return finalUrl
        }
        return raw
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let r = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return nil }
        let ns = text as NSString
        guard let m = r.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}
