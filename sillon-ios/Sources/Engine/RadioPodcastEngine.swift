import Foundation

public enum RadioPodcastEngine {
    public static let curatedStations: [RadioStation] = [
        RadioStation(id: "fip", name: "FIP", streamUrl: "https://icecast.radiofrance.fr/fip-hifi.aac", category: "Éclectique", country: "FR", bitrateKbps: 192),
        RadioStation(id: "fip_groove", name: "FIP Groove", streamUrl: "https://icecast.radiofrance.fr/fipgroove-hifi.aac", category: "Groove", country: "FR", bitrateKbps: 192),
        RadioStation(id: "fip_electro", name: "FIP Électro", streamUrl: "https://icecast.radiofrance.fr/fipelectro-hifi.aac", category: "Électro", country: "FR", bitrateKbps: 192),
        RadioStation(id: "fip_jazz", name: "FIP Jazz", streamUrl: "https://icecast.radiofrance.fr/fipjazz-hifi.aac", category: "Jazz", country: "FR", bitrateKbps: 192),
        RadioStation(id: "fip_rock", name: "FIP Rock", streamUrl: "https://icecast.radiofrance.fr/fiprock-hifi.aac", category: "Rock", country: "FR", bitrateKbps: 192),
        RadioStation(id: "france_inter", name: "France Inter", streamUrl: "https://icecast.radiofrance.fr/franceinter-hifi.aac", category: "Info", country: "FR", bitrateKbps: 192),
        RadioStation(id: "france_culture", name: "France Culture", streamUrl: "https://icecast.radiofrance.fr/franceculture-hifi.aac", category: "Culture", country: "FR", bitrateKbps: 192),
        RadioStation(id: "mouv", name: "Mouv'", streamUrl: "https://icecast.radiofrance.fr/mouv-hifi.aac", category: "Hip-Hop", country: "FR", bitrateKbps: 192),
        RadioStation(id: "nova", name: "Radio Nova", streamUrl: "https://novazz.ice.infomaniak.ch/novazz-128.mp3", category: "Groove", country: "FR", bitrateKbps: 128),
        RadioStation(id: "tsf_jazz", name: "TSF Jazz", streamUrl: "https://tsfjazz.ice.infomaniak.ch/tsfjazz-high.mp3", category: "Jazz", country: "FR", bitrateKbps: 128),
        RadioStation(id: "somafm_groove", name: "Groove Salad", streamUrl: "https://ice2.somafm.com/groovesalad-128-mp3", category: "Ambient", country: "US", bitrateKbps: 128),
        RadioStation(id: "somafm_lush", name: "Lush Radio", streamUrl: "https://ice2.somafm.com/lush-128-mp3", category: "Chill", country: "US", bitrateKbps: 128)
    ]

    private static let radioBrowserHosts = [
        "https://de1.api.radio-browser.info",
        "https://fr1.api.radio-browser.info"
    ]

    public static func searchRadios(query: String, category: String = "") async -> [RadioStation] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = category.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty && (c.isEmpty || c.caseInsensitiveCompare("Tout") == .orderedSame || c.caseInsensitiveCompare("All") == .orderedSame) {
            return curatedStations
        }
        var items = [
            URLQueryItem(name: "limit", value: "24"),
            URLQueryItem(name: "hidebroken", value: "true"),
            URLQueryItem(name: "order", value: "votes"),
            URLQueryItem(name: "reverse", value: "true")
        ]
        if !q.isEmpty { items.append(URLQueryItem(name: "name", value: q)) }
        if !c.isEmpty && c.caseInsensitiveCompare("Tout") != .orderedSame && c.caseInsensitiveCompare("All") != .orderedSame {
            items.append(URLQueryItem(name: "tag", value: c.lowercased()))
        }

        for host in radioBrowserHosts {
            var comps = URLComponents(string: "\(host)/json/stations/search")
            comps?.queryItems = items
            guard let url = comps?.url else { continue }
            if let (data, resp) = try? await URLSession.shared.data(from: url),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                let parsed = parseRadioBrowser(arr)
                if !parsed.isEmpty { return parsed }
            }
        }
        return curatedStations.filter { st in
            (q.isEmpty || st.name.localizedCaseInsensitiveContains(q) || st.category.localizedCaseInsensitiveContains(q)) &&
            (c.isEmpty || c.caseInsensitiveCompare("Tout") == .orderedSame || st.category.localizedCaseInsensitiveContains(c))
        }
    }

    public static func parseRadioBrowser(_ arr: [[String: Any]]) -> [RadioStation] {
        var out: [RadioStation] = []
        var seen = Set<String>()
        for o in arr {
            let url = ((o["url_resolved"] as? String)?.isEmpty == false ? (o["url_resolved"] as? String) : (o["url"] as? String))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard url.lowercased().hasPrefix("https://") || url.lowercased().hasPrefix("http://") else { continue }
            guard seen.insert(url.lowercased()).inserted else { continue }
            let name = String((o["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
            guard !name.isEmpty else { continue }
            let rawTag = (o["tags"] as? String ?? "").split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
            let cat = rawTag.isEmpty ? "Radio" : String(rawTag.prefix(1).uppercased() + rawTag.dropFirst()).prefix(20)
            let uid = (o["stationuuid"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? String(url.hashValue)
            let fav = (o["favicon"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(RadioStation(
                id: "radio_\(uid)",
                name: name,
                streamUrl: url,
                category: String(cat),
                country: String(((o["countrycode"] as? String) ?? "INT").uppercased().prefix(4)),
                bitrateKbps: max(32, o["bitrate"] as? Int ?? 128),
                artworkUrl: fav.hasPrefix("http") ? fav : ""
            ))
        }
        return out
    }

    public static func loadTopPodcasts(country: String = "fr") async -> [PodcastShow] {
        let cc = String(country.lowercased().prefix(2))
        guard let url = URL(string: "https://itunes.apple.com/\(cc)/rss/toppodcasts/limit=18/json"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let feed = root["feed"] as? [String: Any],
              let entries = feed["entry"] as? [[String: Any]] else { return [] }

        let ids: [String] = entries.compactMap { entry in
            ((entry["id"] as? [String: Any])?["attributes"] as? [String: Any])?["im:id"] as? String
        }
        guard !ids.isEmpty,
              let lookupUrl = URL(string: "https://itunes.apple.com/lookup?id=\(ids.joined(separator: ","))&entity=podcast"),
              let (ldata, _) = try? await URLSession.shared.data(from: lookupUrl) else { return [] }
        return parsePodcastLookup(ldata)
    }

    public static func searchPodcasts(query: String, country: String = "fr") async -> [PodcastShow] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return await loadTopPodcasts(country: country) }
        var comps = URLComponents(string: "https://itunes.apple.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "term", value: q),
            URLQueryItem(name: "media", value: "podcast"),
            URLQueryItem(name: "country", value: country.lowercased()),
            URLQueryItem(name: "limit", value: "20")
        ]
        guard let url = comps?.url, let (data, _) = try? await URLSession.shared.data(from: url) else { return [] }
        return parsePodcastLookup(data)
    }

    private static func parsePodcastLookup(_ data: Data) -> [PodcastShow] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = root["results"] as? [[String: Any]] else { return [] }
        return results.compactMap { o in
            let feed = (o["feedUrl"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard feed.hasPrefix("http") else { return nil }
            let title = ((o["collectionName"] as? String) ?? (o["trackName"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let cid = (o["collectionId"] as? Int).map(String.init) ?? String(feed.hashValue)
            return PodcastShow(
                id: cid,
                title: title,
                author: (o["artistName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                feedUrl: feed,
                artworkUrl: (o["artworkUrl600"] as? String) ?? (o["artworkUrl100"] as? String) ?? "",
                genre: (o["primaryGenreName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    public static func fetchEpisodes(for show: PodcastShow, maxEpisodes: Int = 30) async -> [PodcastEpisode] {
        guard let url = URL(string: show.feedUrl),
              let (data, _) = try? await URLSession.shared.data(from: url) else { return [] }
        return parseRssXml(data: data, showId: show.id, showTitle: show.title, fallbackArtwork: show.artworkUrl, maxEpisodes: maxEpisodes)
    }

    public static func parseDurationSec(_ raw: String) -> Int {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let secs = Int(s) { return max(0, secs) }
        let parts = s.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        return 0
    }

    public static func parseRssXml(data: Data, showId: String, showTitle: String, fallbackArtwork: String = "", maxEpisodes: Int = 30) -> [PodcastEpisode] {
        let delegate = RssParserDelegate(showId: showId, showTitle: showTitle, fallbackArtwork: fallbackArtwork, maxEpisodes: maxEpisodes)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        parser.parse()
        return delegate.episodes
    }

    private final class RssParserDelegate: NSObject, XMLParserDelegate {
        let showId: String
        let showTitle: String
        let fallbackArtwork: String
        let maxEpisodes: Int
        var episodes: [PodcastEpisode] = []

        private var inItem = false
        private var currentElement = ""
        private var title = ""
        private var desc = ""
        private var audioUrl = ""
        private var durationRaw = ""
        private var pubDate = ""
        private var guid = ""
        private var artwork = ""

        init(showId: String, showTitle: String, fallbackArtwork: String, maxEpisodes: Int) {
            self.showId = showId
            self.showTitle = showTitle
            self.fallbackArtwork = fallbackArtwork
            self.maxEpisodes = maxEpisodes
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let el = elementName.lowercased()
            if el == "item" {
                inItem = true
                title = ""; desc = ""; audioUrl = ""; durationRaw = ""; pubDate = ""; guid = ""; artwork = ""
            } else if inItem {
                currentElement = el
                if el == "enclosure", let u = attributeDict["url"], u.hasPrefix("http") {
                    audioUrl = u.trimmingCharacters(in: .whitespacesAndNewlines)
                } else if el == "itunes:image", let href = attributeDict["href"], href.hasPrefix("http") {
                    artwork = href.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard inItem else { return }
            switch currentElement {
            case "title": title += string
            case "description", "itunes:summary": desc += string
            case "itunes:duration", "duration": durationRaw += string
            case "pubdate": pubDate += string
            case "guid": guid += string
            default: break
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let el = elementName.lowercased()
            if el == "item", inItem {
                inItem = false
                if episodes.count < maxEpisodes {
                    let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleanTitle.isEmpty && !audioUrl.isEmpty {
                        let cleanDesc = desc.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        let rawId = guid.trimmingCharacters(in: .whitespacesAndNewlines)
                        let epId = "pod_\(abs((rawId.isEmpty ? audioUrl : rawId).hashValue))"
                        episodes.append(PodcastEpisode(
                            id: epId,
                            showId: showId,
                            showTitle: showTitle,
                            title: String(cleanTitle.prefix(160)),
                            description: String(cleanDesc.prefix(260)),
                            audioUrl: audioUrl,
                            durationSec: RadioPodcastEngine.parseDurationSec(durationRaw),
                            pubDate: String(pubDate.trimmingCharacters(in: .whitespacesAndNewlines).prefix(26)),
                            artworkUrl: artwork.isEmpty ? fallbackArtwork : artwork
                        ))
                    }
                }
            }
            currentElement = ""
        }
    }
}
