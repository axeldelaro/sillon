import Foundation
import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

public enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case fr
    case en
    public var id: String { rawValue }
    public var label: String { self == .en ? "English" : "Français" }
}

public enum IntroSkipMode: String, Codable, CaseIterable, Identifiable {
    case conservative
    case balanced
    case aggressive
    public var id: String { rawValue }
    public func label(en: Bool) -> String {
        switch self {
        case .conservative: return en ? "Conservative" : "Prudent"
        case .balanced: return en ? "Balanced" : "Équilibré"
        case .aggressive: return en ? "Full" : "Complet"
        }
    }
}

public struct MarvinThemePalette: Equatable {
    public let canvas: Color
    public let surface: Color
    public let recessed: Color
    public let hover: Color
    public let topGlow: Color
    public let accent: Color
    public let textPrimary: Color
    public let textSecondary: Color
    public let textMuted: Color
    public let success: Color
    public let error: Color
    public let isDark: Bool
}

public enum MarvinTheme: String, Codable, CaseIterable, Identifiable {
    case obsidianCobalt = "obsidian_cobalt"
    case dynamicArt = "dynamic_art"
    case vinylGold = "vinyl_gold"
    case nocturneEmerald = "nocturne_emerald"
    case crimsonVelvet = "crimson_velvet"
    case amethystSynth = "amethyst_synth"
    case arcticGlacier = "arctic_glacier"
    case analogCopper = "analog_copper"
    case pureAmoled = "pure_amoled"
    case sakuraDusk = "sakura_dusk"
    case titaniumSlate = "titanium_slate"
    case carbonLime = "carbon_lime"
    case abyssalOcean = "abyssal_ocean"
    case bordeauxLounge = "bordeaux_lounge"
    case espressoCrema = "espresso_crema"
    case ivoryPaper = "ivory_paper"
    case alabasterStudio = "alabaster_studio"
    case morningSage = "morning_sage"
    case lavenderMist = "lavender_mist"
    case pearlRose = "pearl_rose"
    case desertSand = "desert_sand"
    case nordicFrost = "nordic_frost"

    public var id: String { rawValue }

    public var isDark: Bool {
        switch self {
        case .ivoryPaper, .alabasterStudio, .morningSage, .lavenderMist, .pearlRose, .desertSand, .nordicFrost:
            return false
        default:
            return true
        }
    }

    public func label(en: Bool) -> String {
        switch self {
        case .obsidianCobalt: return en ? "Obsidian Cobalt" : "Obsidienne Cobalt"
        case .dynamicArt: return en ? "Live Artwork" : "Pochette Live"
        case .vinylGold: return en ? "Vinyl & Gold" : "Or & Vinyle"
        case .nocturneEmerald: return en ? "Nocturne Emerald" : "Émeraude Nuit"
        case .crimsonVelvet: return en ? "Crimson Velvet" : "Rubis Carmin"
        case .amethystSynth: return en ? "Amethyst Synth" : "Améthyste Synth"
        case .arcticGlacier: return en ? "Arctic Glacier" : "Glacier Arctique"
        case .analogCopper: return en ? "Analog Copper" : "Cuivre Analogique"
        case .pureAmoled: return en ? "Pure Midnight OLED" : "Minuit OLED Pur"
        case .sakuraDusk: return en ? "Sakura Dusk" : "Sakura Nuit"
        case .titaniumSlate: return en ? "Titanium" : "Titane"
        case .carbonLime: return en ? "Carbon" : "Carbone"
        case .abyssalOcean: return en ? "Deep Ocean" : "Océan"
        case .bordeauxLounge: return "Bordeaux"
        case .espressoCrema: return "Espresso"
        case .ivoryPaper: return en ? "Ivory Paper" : "Papier Ivoire"
        case .alabasterStudio: return en ? "Alabaster Studio" : "Albâtre Studio"
        case .morningSage: return en ? "Morning Sage" : "Sauge Matinale"
        case .lavenderMist: return en ? "Lavender Mist" : "Brume Lavande"
        case .pearlRose: return en ? "Pearl" : "Perle"
        case .desertSand: return en ? "Sand" : "Sable"
        case .nordicFrost: return en ? "Nordic" : "Nordique"
        }
    }

    public func tagline(en: Bool) -> String {
        switch self {
        case .obsidianCobalt: return en ? "OLED velvet & studio cobalt" : "Velours OLED & bleu studio"
        case .dynamicArt: return en ? "Adapts to the active cover" : "S'adapte au titre en cours"
        case .vinylGold: return en ? "Warm noir & champagne gold" : "Noir chaud & or champagne"
        case .nocturneEmerald: return en ? "Deep forest & neon emerald" : "Forêt profonde & néon vert"
        case .crimsonVelvet: return en ? "Dark velvet & vivid ruby" : "Velours sombre & rubis vif"
        case .amethystSynth: return en ? "Midnight plum & synth violet" : "Prune nocturne & violet"
        case .arcticGlacier: return en ? "Polar slate & icy cyan" : "Ardoise polaire & cyan glacé"
        case .analogCopper: return en ? "Warm charcoal & copper" : "Charbon chaud & cuivre"
        case .pureAmoled: return en ? "True black & silver" : "Noir absolu & argent"
        case .sakuraDusk: return en ? "Twilight indigo & pink" : "Indigo crépuscule & rose"
        case .titaniumSlate: return en ? "Brushed metal & steel" : "Métal brossé & acier clair"
        case .carbonLime: return en ? "Carbon weave & studio lime" : "Fibre noire & vert studio"
        case .abyssalOcean: return en ? "Abyssal navy & turquoise" : "Bleu abyssal & turquoise"
        case .bordeauxLounge: return en ? "Dark mahogany & garnet" : "Acajou sombre & grenat"
        case .espressoCrema: return en ? "Dark roast & warm crema" : "Torréfaction & caramel doux"
        case .ivoryPaper: return en ? "Editorial warm light" : "Clair éditorial & ambre"
        case .alabasterStudio: return en ? "Architectural daylight" : "Clair architectural & saphir"
        case .morningSage: return en ? "Botanical daylight" : "Clair botanique & pin"
        case .lavenderMist: return en ? "Velvet mist & indigo" : "Clair velouté & indigo"
        case .pearlRose: return en ? "Soft pearl & coral" : "Nacre claire & corail"
        case .desertSand: return en ? "Natural linen & terracotta" : "Lin naturel & terre cuite"
        case .nordicFrost: return en ? "Polar frost & fjord teal" : "Givre polaire & bleu fjord"
        }
    }

    public var hexTokens: (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32) {
        // (canvas, surface, recessed, hover, topGlow, accent, textPrimary, textSecondary, textMuted)
        switch self {
        case .obsidianCobalt: return (0x050608, 0x0E1118, 0x151A24, 0x1F2634, 0x111D33, 0x4F9FFF, 0xF8FAFD, 0xA1ABC0, 0x667187)
        case .dynamicArt:     return (0x050608, 0x0F1219, 0x161B25, 0x212836, 0x182032, 0x5FA8FF, 0xF8FAFD, 0xA4AEC2, 0x687389)
        case .vinylGold:      return (0x080705, 0x14110D, 0x1D1812, 0x2A2219, 0x281F11, 0xF0B44C, 0xFCF9F2, 0xB8AD9C, 0x7B7060)
        case .nocturneEmerald:return (0x040907, 0x0B1410, 0x121F19, 0x1B2E26, 0x0D281D, 0x28E08A, 0xF3FBF7, 0x9AB8AA, 0x5D7B6E)
        case .crimsonVelvet:  return (0x0A0507, 0x160D11, 0x201419, 0x2E1D24, 0x2D101B, 0xFF4F70, 0xFDF5F7, 0xC0A1AC, 0x81636E)
        case .amethystSynth:  return (0x07050D, 0x110D1B, 0x1A1428, 0x251D38, 0x20123A, 0xA974FF, 0xF9F6FE, 0xB0A3C8, 0x72648B)
        case .arcticGlacier:  return (0x050A0F, 0x0C151F, 0x13202E, 0x1C2E42, 0x0D2538, 0x38D6FF, 0xF2FBFF, 0x98B4C7, 0x5D788B)
        case .analogCopper:   return (0x0A0705, 0x16100C, 0x211812, 0x2F221A, 0x2E190C, 0xF97316, 0xFFF8F3, 0xC2AA9B, 0x836B5D)
        case .pureAmoled:     return (0x000000, 0x0A0B0E, 0x12141A, 0x1C2029, 0x0C0E14, 0xE6EDF8, 0xFFFFFF, 0xA0A8B8, 0x636B7A)
        case .sakuraDusk:     return (0x09060D, 0x140F1B, 0x1E1728, 0x2B2138, 0x2A142D, 0xF472B6, 0xFDF6FA, 0xC0A6BB, 0x80687C)
        case .titaniumSlate:  return (0x080A0D, 0x12161C, 0x191F27, 0x242C37, 0x16212E, 0x7CB4E8, 0xF6F9FC, 0xA3B0BF, 0x687687)
        case .carbonLime:     return (0x060806, 0x101310, 0x171C17, 0x222922, 0x172410, 0xA3E635, 0xF7FAF5, 0xA7B5A1, 0x6B7A65)
        case .abyssalOcean:   return (0x040911, 0x0A1422, 0x112033, 0x192E47, 0x0B273A, 0x14D4C8, 0xF2FCFB, 0x96B5BC, 0x5A7982)
        case .bordeauxLounge: return (0x0C0506, 0x170B0E, 0x231116, 0x321920, 0x2F1119, 0xE85D75, 0xFCF4F6, 0xC0A1A8, 0x82646B)
        case .espressoCrema:  return (0x0A0806, 0x16110D, 0x201913, 0x2E241C, 0x291D13, 0xDCA168, 0xFCF8F3, 0xBCAE9F, 0x7E7062)
        case .ivoryPaper:     return (0xFAF7F2, 0xFFFFFF, 0xF1ECE2, 0xE6DFD2, 0xF2E8D8, 0xC46D12, 0x17130E, 0x635A4E, 0x93887A)
        case .alabasterStudio:return (0xF5F7FB, 0xFFFFFF, 0xEAEFF7, 0xDEE6F3, 0xE2ECFC, 0x2270E0, 0x0C1018, 0x535D70, 0x818C9F)
        case .morningSage:    return (0xF2F7F4, 0xFFFFFF, 0xE5EFE9, 0xD7E6DD, 0xDCEEE4, 0x118A52, 0x0E1A14, 0x4C6356, 0x7B9285)
        case .lavenderMist:   return (0xF5F3FA, 0xFFFFFF, 0xEBE7F5, 0xDFD9EE, 0xE6DFF8, 0x6A45E6, 0x14111F, 0x5A5370, 0x8881A0)
        case .pearlRose:      return (0xFCF6F7, 0xFFFFFF, 0xF5E8EB, 0xEBD9DE, 0xF8E3E8, 0xD63B5A, 0x1C1014, 0x685259, 0x968087)
        case .desertSand:     return (0xF7F3EC, 0xFFFDF9, 0xEDE6DA, 0xE2D9C9, 0xEFE4D2, 0xB85428, 0x1A140F, 0x63564B, 0x918377)
        case .nordicFrost:    return (0xF2F7F9, 0xFFFFFF, 0xE4EEF2, 0xD5E4EA, 0xD9ECF2, 0x0E7C90, 0x0B181C, 0x4B6168, 0x7A9199)
        }
    }

    public var palette: MarvinThemePalette {
        let t = hexTokens
        return MarvinThemePalette(
            canvas: Color(hex: t.0),
            surface: Color(hex: t.1),
            recessed: Color(hex: t.2),
            hover: Color(hex: t.3),
            topGlow: Color(hex: t.4),
            accent: Color(hex: t.5),
            textPrimary: Color(hex: t.6),
            textSecondary: Color(hex: t.7),
            textMuted: Color(hex: t.8),
            success: Color(hex: isDark ? 0x28D984 : 0x139853),
            error: Color(hex: isDark ? 0xF25C6E : 0xD03D3D),
            isDark: isDark
        )
    }
}

public struct TrackItem: Identifiable, Codable, Hashable {
    public var id: String
    public var title: String
    public var artist: String
    public var artistId: String?
    public var album: String
    public var albumId: String?
    public var durationSec: Int
    public var thumbnailUrl: String
    public var previewUrl: String
    public var source: String
    public var directUrl: String?
    public var explicit: Bool

    public init(
        id: String,
        title: String,
        artist: String,
        artistId: String? = nil,
        album: String = "",
        albumId: String? = nil,
        durationSec: Int = 0,
        thumbnailUrl: String = "",
        previewUrl: String = "",
        source: String = "deezer",
        directUrl: String? = nil,
        explicit: Bool = false
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.artistId = artistId
        self.album = album
        self.albumId = albumId
        self.durationSec = durationSec
        self.thumbnailUrl = thumbnailUrl
        self.previewUrl = previewUrl
        self.source = source
        self.directUrl = directUrl
        self.explicit = explicit
    }

    public var matchKey: String {
        let a = artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !a.isEmpty && !t.isEmpty { return "\(a)::\(t)" }
        return id.lowercased()
    }

    public var isLiveRadio: Bool {
        source.lowercased() == "radio" || id.hasPrefix("radio_")
    }

    public var isPodcast: Bool {
        source.lowercased() == "podcast" || id.hasPrefix("pod_")
    }

    public var durationText: String {
        if isLiveRadio { return "DIRECT" }
        guard durationSec > 0 else { return "--:--" }
        let m = durationSec / 60
        let s = durationSec % 60
        return String(format: "%d:%02d", m, s)
    }
}

public struct ArtistSummary: Identifiable, Codable, Hashable {
    public var id: String
    public var name: String
    public var pictureUrl: String
    public var fanCount: Int

    public init(id: String, name: String, pictureUrl: String = "", fanCount: Int = 0) {
        self.id = id
        self.name = name
        self.pictureUrl = pictureUrl
        self.fanCount = fanCount
    }
}

public struct AlbumSummary: Identifiable, Codable, Hashable {
    public var id: String
    public var title: String
    public var artistName: String
    public var coverUrl: String
    public var releaseDate: String
    public var recordType: String

    public init(id: String, title: String, artistName: String = "", coverUrl: String = "", releaseDate: String = "", recordType: String = "album") {
        self.id = id
        self.title = title
        self.artistName = artistName
        self.coverUrl = coverUrl
        self.releaseDate = releaseDate
        self.recordType = recordType
    }
}

public struct ArtistProfile: Identifiable {
    public var id: String { artist.id }
    public var artist: ArtistSummary
    public var topTracks: [TrackItem]
    public var albums: [AlbumSummary]
    public var relatedArtists: [ArtistSummary]
}

public struct UserPlaylist: Identifiable, Codable, Hashable {
    public var id: String
    public var name: String
    public var tracks: [TrackItem]
    public var isFavorites: Bool
    public var createdAt: TimeInterval

    public init(id: String = UUID().uuidString, name: String, tracks: [TrackItem] = [], isFavorites: Bool = false, createdAt: TimeInterval = Date().timeIntervalSince1970) {
        self.id = id
        self.name = name
        self.tracks = tracks
        self.isFavorites = isFavorites
        self.createdAt = createdAt
    }

    public var coverUrl: String {
        tracks.first(where: { !$0.thumbnailUrl.isEmpty })?.thumbnailUrl ?? ""
    }
}

public struct PersonalMix: Identifiable, Codable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var badge: String
    public var accentHex: UInt32
    public var tracks: [TrackItem]
    public var coverUrl: String { tracks.first(where: { !$0.thumbnailUrl.isEmpty })?.thumbnailUrl ?? "" }
}

public enum FlowMood: String, CaseIterable, Identifiable {
    case myFlow = "my_flow"
    case motivation
    case chill
    case focus
    case party
    case discovery

    public var id: String { rawValue }
    public func label(en: Bool) -> String {
        switch self {
        case .myFlow: return en ? "My Flow" : "Mon Flow"
        case .motivation: return "Motivation"
        case .chill: return en ? "Chill" : "Détente"
        case .focus: return "Focus"
        case .party: return en ? "Party" : "Soirée"
        case .discovery: return en ? "Discovery" : "Découverte"
        }
    }
    public var genreId: Int {
        switch self {
        case .myFlow: return 0
        case .motivation: return 116
        case .chill: return 165
        case .focus: return 129
        case .party: return 113
        case .discovery: return 85
        }
    }
}

public struct RadioStation: Identifiable, Codable, Hashable {
    public var id: String
    public var name: String
    public var streamUrl: String
    public var category: String
    public var country: String
    public var bitrateKbps: Int
    public var artworkUrl: String

    public init(id: String, name: String, streamUrl: String, category: String, country: String = "FR", bitrateKbps: Int = 128, artworkUrl: String = "") {
        self.id = id
        self.name = name
        self.streamUrl = streamUrl
        self.category = category
        self.country = country
        self.bitrateKbps = bitrateKbps
        self.artworkUrl = artworkUrl
    }

    public func toTrackItem() -> TrackItem {
        TrackItem(
            id: id.hasPrefix("radio_") ? id : "radio_\(id)",
            title: name,
            artist: "\(category) · Direct",
            album: country,
            durationSec: 0,
            thumbnailUrl: artworkUrl,
            source: "radio",
            directUrl: streamUrl
        )
    }
}

public struct PodcastShow: Identifiable, Codable, Hashable {
    public var id: String
    public var title: String
    public var author: String
    public var feedUrl: String
    public var artworkUrl: String
    public var genre: String
}

public struct PodcastEpisode: Identifiable, Codable, Hashable {
    public var id: String
    public var showId: String
    public var showTitle: String
    public var title: String
    public var description: String
    public var audioUrl: String
    public var durationSec: Int
    public var pubDate: String
    public var artworkUrl: String

    public func toTrackItem() -> TrackItem {
        TrackItem(
            id: id.hasPrefix("pod_") ? id : "pod_\(id)",
            title: title,
            artist: showTitle,
            album: String(pubDate.prefix(16)),
            durationSec: durationSec,
            thumbnailUrl: artworkUrl,
            source: "podcast",
            directUrl: audioUrl
        )
    }
}

public struct LyricLine: Identifiable, Equatable {
    public let id = UUID()
    public let timeMs: Int
    public let text: String
}

public struct FollowedArtist: Identifiable, Codable, Hashable {
    public var id: String
    public var name: String
    public var pictureUrl: String
    public var followedAt: TimeInterval
}

public struct ListeningStats: Codable {
    public var totalPlays: Int = 0
    public var totalListeningSec: Int = 0
    public var artistPlays: [String: Int] = [:]
    public var trackPlays: [String: Int] = [:]
    public var recentTracks: [TrackItem] = []
    public var dislikedKeys: [String] = []
}

public struct AppSettings: Codable {
    public var theme: MarvinTheme = .obsidianCobalt
    public var language: AppLanguage = .fr
    public var playbackSpeed: Double = 1.0
    public var crossfadeSec: Int = 0
    public var autoMixEnabled: Bool = false
    public var podcastSkipSilence: Bool = false
    public var introSkipEnabled: Bool = true
    public var introSkipMode: IntroSkipMode = .balanced
    public var hideExplicit: Bool = false
    public var smartOfflineBudgetMb: Int = 500
    public var offlineMode: Bool = false
    public var excludedTastePlaylistIds: [String] = []
    public var accountPseudo: String = ""
    public var canvasVideoEnabled: Bool = true
    public var audioDeviceProfiles: [String: AudioDeviceProfile] = [:]
}
