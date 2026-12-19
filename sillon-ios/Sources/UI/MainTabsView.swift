import SwiftUI

// MARK: - Tab 1: Home / Accueil
public struct HomeTabView: View {
    @EnvironmentObject var vm: MarvinViewModel
    @Binding var activeSheet: ActiveSheet?
    @Binding var showDrivingMode: Bool

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let base = (h >= 18 || h < 5) ? (vm.isEnglish ? "Good evening" : "Bonsoir") : (vm.isEnglish ? "Good day" : "Bonjour")
        let pseudo = vm.settings.accountPseudo.trimmingCharacters(in: .whitespacesAndNewlines)
        return pseudo.isEmpty ? base : "\(base) \(pseudo)"
    }

    public var body: some View {
        let p = vm.palette
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("MARVIN")
                                .font(.caption.weight(.heavy))
                                .tracking(2)
                                .foregroundStyle(p.accent)
                            Text(greeting)
                                .font(.title.bold())
                                .foregroundStyle(p.textPrimary)
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            Button { showDrivingMode = true } label: {
                                Image(systemName: "car.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(p.textPrimary)
                                    .frame(width: 38, height: 38)
                                    .background(p.surface)
                                    .clipShape(Circle())
                            }
                            Button { activeSheet = .recognize } label: {
                                Image(systemName: "mic.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(p.accent)
                                    .frame(width: 38, height: 38)
                                    .background(p.surface)
                                    .clipShape(Circle())
                            }
                            Button { activeSheet = .settings } label: {
                                Image(systemName: "gearshape.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(p.textPrimary)
                                    .frame(width: 38, height: 38)
                                    .background(p.surface)
                                    .clipShape(Circle())
                            }
                        }
                    }

                    // Quick Hub Chips (Sorties, Radios, Blind Test, Bilan, Jam BLE)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            hubChip(title: vm.isEnglish ? "Releases" : "Sorties", icon: "bell.badge.fill", highlight: false) {
                                activeSheet = .newReleases
                            }
                            hubChip(title: vm.isEnglish ? "Radio & Podcasts" : "Radios & Podcasts", icon: "antenna.radiowaves.left.and.right", highlight: false) {
                                activeSheet = .radioPodcast
                            }
                            hubChip(title: "Blind Test", icon: "star.fill", highlight: false) {
                                activeSheet = .blindTest
                            }
                            hubChip(title: vm.isEnglish ? "Recap" : "Bilan", icon: "chart.bar.fill", highlight: false) {
                                activeSheet = .wrapped
                            }
                            let jamActive = vm.bleJam.isHosting || vm.bleJam.connectedHostName != nil
                            hubChip(title: jamActive ? "Jam Actif" : "Jam", icon: "dot.radiowaves.left.and.right", highlight: jamActive) {
                                activeSheet = .jam
                            }
                            hubChip(title: vm.isEnglish ? "Import" : "Importer", icon: "square.and.arrow.down", highlight: false) {
                                activeSheet = .importPlaylist
                            }
                        }
                    }

                    // Flow Moods
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Flow")
                            .font(.headline.bold())
                            .foregroundStyle(p.textPrimary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(FlowMood.allCases) { mood in
                                    let active = vm.activeFlowMood == mood
                                    Button {
                                        Task { await vm.launchFlow(mood: mood) }
                                    } label: {
                                        Text(mood.label(en: vm.isEnglish))
                                            .font(.subheadline.weight(.semibold))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 9)
                                            .background(active ? p.accent : p.surface)
                                            .foregroundStyle(active ? (p.isDark ? Color.black : Color.white) : p.textPrimary)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }
                    }

                    // Personal Mixes Rail
                    if !vm.personalMixes.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(vm.isEnglish ? "Made for you" : "Mixes pour vous")
                                .font(.headline.bold())
                                .foregroundStyle(p.textPrimary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(vm.personalMixes) { mix in
                                        Button {
                                            if let first = mix.tracks.first {
                                                vm.play(track: first, in: mix.tracks)
                                            }
                                        } label: {
                                            VStack(alignment: .leading, spacing: 6) {
                                                ZStack(alignment: .topLeading) {
                                                    ArtworkView(urlString: mix.coverUrl, size: 144, cornerRadius: 14)
                                                    Text(mix.badge)
                                                        .font(.system(size: 9, weight: .heavy))
                                                        .padding(.horizontal, 7)
                                                        .padding(.vertical, 3)
                                                        .background(Color(hex: mix.accentHex))
                                                        .foregroundStyle(.black)
                                                        .clipShape(Capsule())
                                                        .padding(8)
                                                }
                                                Text(mix.title)
                                                    .font(.subheadline.weight(.bold))
                                                    .foregroundStyle(p.textPrimary)
                                                    .lineLimit(1)
                                                Text(mix.subtitle)
                                                    .font(.caption)
                                                    .foregroundStyle(p.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 144)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    // Recently Played
                    if !vm.stats.recentTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(vm.isEnglish ? "Recently played" : "Écoutés récemment")
                                .font(.headline.bold())
                                .foregroundStyle(p.textPrimary)
                            ForEach(vm.stats.recentTracks.prefix(6)) { tr in
                                TrackRowView(track: tr, context: vm.stats.recentTracks)
                            }
                        }
                    }

                    // Trending / For You
                    if !vm.trendingTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(vm.isEnglish ? "Trending now" : "Tendances du moment")
                                .font(.headline.bold())
                                .foregroundStyle(p.textPrimary)
                            ForEach(vm.trendingTracks.prefix(12)) { tr in
                                TrackRowView(track: tr, context: vm.trendingTracks)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 130)
            }
            .background(
                LinearGradient(colors: [p.topGlow, p.canvas], startPoint: .top, endPoint: .center)
                    .ignoresSafeArea()
            )
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func hubChip(title: String, icon: String, highlight: Bool, action: @escaping () -> Void) -> some View {
        let p = vm.palette
        return Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(highlight ? p.success : p.accent)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(highlight ? p.success.opacity(0.18) : p.surface)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(highlight ? p.success : p.textMuted.opacity(0.2), lineWidth: 1))
        }
    }
}

// MARK: - Tab 2: Explore & Search
public struct ExploreTabView: View {
    @EnvironmentObject var vm: MarvinViewModel
    @State private var queryText: String = ""

    private let genres: [(Int, String)] = [
        (0, "Tendances"), (116, "Rap / Hip-Hop"), (106, "Électro"),
        (132, "Pop"), (152, "Rock"), (165, "R&B"), (85, "Alternatif"), (129, "Jazz")
    ]

    public var body: some View {
        let p = vm.palette
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Search bar
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(p.textMuted)
                        TextField(vm.isEnglish ? "Song, artist, album…" : "Titre, artiste, album…", text: $queryText)
                            .foregroundStyle(p.textPrimary)
                            .submitLabel(.search)
                            .onSubmit { Task { await vm.performSearch(queryText) } }
                        if !queryText.isEmpty {
                            Button {
                                queryText = ""
                                Task { await vm.performSearch("") }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(p.textMuted)
                            }
                        }
                    }
                    .padding(12)
                    .background(p.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    if vm.isSearching {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    } else if !vm.searchQuery.isEmpty {
                        if !vm.searchResult.artists.isEmpty {
                            Text(vm.isEnglish ? "Artists" : "Artistes").font(.headline.bold()).foregroundStyle(p.textPrimary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(vm.searchResult.artists) { artist in
                                        NavigationLink {
                                            ArtistDetailView(artistId: artist.id, fallbackName: artist.name)
                                        } label: {
                                            VStack(spacing: 6) {
                                                ArtworkView(urlString: artist.pictureUrl, size: 78, cornerRadius: 39)
                                                Text(artist.name).font(.caption.weight(.semibold)).foregroundStyle(p.textPrimary).lineLimit(1)
                                            }.frame(width: 84)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        if !vm.searchResult.albums.isEmpty {
                            Text("Albums").font(.headline.bold()).foregroundStyle(p.textPrimary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(vm.searchResult.albums) { alb in
                                        NavigationLink {
                                            AlbumDetailView(album: alb)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                ArtworkView(urlString: alb.coverUrl, size: 120, cornerRadius: 12)
                                                Text(alb.title).font(.caption.weight(.bold)).foregroundStyle(p.textPrimary).lineLimit(1)
                                                Text(alb.artistName).font(.caption2).foregroundStyle(p.textSecondary).lineLimit(1)
                                            }.frame(width: 120)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        if !vm.searchResult.tracks.isEmpty {
                            Text(vm.isEnglish ? "Tracks" : "Titres").font(.headline.bold()).foregroundStyle(p.textPrimary)
                            ForEach(vm.searchResult.tracks) { tr in
                                TrackRowView(track: tr, context: vm.searchResult.tracks)
                            }
                        }
                    } else {
                        Text(vm.isEnglish ? "Browse genres" : "Explorer par genre")
                            .font(.headline.bold())
                            .foregroundStyle(p.textPrimary)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(genres, id: \.0) { gid, label in
                                Button {
                                    Task {
                                        let tracks = await CatalogEngine.shared.fetchChartTracks(genreId: gid, hideExplicit: vm.settings.hideExplicit)
                                        if let first = tracks.first { vm.play(track: first, in: tracks) }
                                    }
                                } label: {
                                    HStack {
                                        Text(label).font(.subheadline.weight(.bold)).foregroundStyle(p.textPrimary)
                                        Spacer()
                                        Image(systemName: "play.fill").font(.caption).foregroundStyle(p.accent)
                                    }
                                    .padding(14)
                                    .background(p.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 130)
            }
            .background(p.canvas.ignoresSafeArea())
            .navigationTitle(vm.isEnglish ? "Explore" : "Explorer")
        }
    }
}

public struct ArtistDetailView: View {
    let artistId: String
    let fallbackName: String
    @EnvironmentObject var vm: MarvinViewModel
    @State private var profile: ArtistProfile? = nil

    public var body: some View {
        let p = vm.palette
        ScrollView {
            if let prof = profile {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        ArtworkView(urlString: prof.artist.pictureUrl, size: 84, cornerRadius: 42)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(prof.artist.name).font(.title2.bold()).foregroundStyle(p.textPrimary)
                            let following = vm.isFollowingArtist(id: prof.artist.id, name: prof.artist.name)
                            HStack(spacing: 8) {
                                Button {
                                    if let first = prof.topTracks.first { vm.play(track: first, in: prof.topTracks) }
                                } label: {
                                    Label(vm.isEnglish ? "Play" : "Lire", systemImage: "play.fill")
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                        .background(p.accent).foregroundStyle(.black).clipShape(Capsule())
                                }
                                Button {
                                    vm.toggleFollowArtist(prof.artist)
                                } label: {
                                    Text(following ? (vm.isEnglish ? "Following" : "Suivi") : (vm.isEnglish ? "Follow" : "Suivre"))
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                        .background(following ? p.accent.opacity(0.2) : p.surface)
                                        .foregroundStyle(following ? p.accent : p.textPrimary)
                                        .clipShape(Capsule())
                                        .overlay(Capsule().stroke(following ? p.accent : p.textMuted.opacity(0.3), lineWidth: 1))
                                }
                            }
                        }
                    }

                    Text(vm.isEnglish ? "Popular" : "Titres populaires").font(.headline.bold()).foregroundStyle(p.textPrimary)
                    ForEach(prof.topTracks) { tr in
                        TrackRowView(track: tr, context: prof.topTracks)
                    }

                    if !prof.albums.isEmpty {
                        Text("Discographie").font(.headline.bold()).foregroundStyle(p.textPrimary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(prof.albums) { alb in
                                    NavigationLink { AlbumDetailView(album: alb) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            ArtworkView(urlString: alb.coverUrl, size: 120, cornerRadius: 12)
                                            Text(alb.title).font(.caption.weight(.bold)).foregroundStyle(p.textPrimary).lineLimit(1)
                                            Text(String(alb.releaseDate.prefix(4))).font(.caption2).foregroundStyle(p.textSecondary)
                                        }.frame(width: 120)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 120)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
            }
        }
        .background(p.canvas.ignoresSafeArea())
        .navigationTitle(fallbackName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            profile = await CatalogEngine.shared.fetchArtistProfile(artistId: artistId)
        }
    }
}

public struct AlbumDetailView: View {
    let album: AlbumSummary
    @EnvironmentObject var vm: MarvinViewModel
    @State private var tracks: [TrackItem] = []

    public var body: some View {
        let p = vm.palette
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    ArtworkView(urlString: album.coverUrl, size: 92, cornerRadius: 12)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(album.title).font(.title3.bold()).foregroundStyle(p.textPrimary)
                        Text(album.artistName).font(.subheadline).foregroundStyle(p.textSecondary)
                        if !tracks.isEmpty {
                            Button {
                                vm.play(track: tracks[0], in: tracks)
                            } label: {
                                Label("Tout lire", systemImage: "play.fill")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(p.accent).foregroundStyle(.black).clipShape(Capsule())
                            }.padding(.top, 4)
                        }
                    }
                }
                if tracks.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 30)
                } else {
                    ForEach(tracks) { tr in
                        TrackRowView(track: tr, context: tracks)
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 120)
        }
        .background(p.canvas.ignoresSafeArea())
        .navigationTitle(album.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            tracks = await CatalogEngine.shared.fetchAlbumTracks(albumId: album.id, fallbackCover: album.coverUrl)
        }
    }
}

// MARK: - Tab 3: Playlists
public struct PlaylistsTabView: View {
    @EnvironmentObject var vm: MarvinViewModel
    @Binding var activeSheet: ActiveSheet?
    @State private var showCreateAlert = false
    @State private var newName = ""

    public var body: some View {
        let p = vm.palette
        NavigationStack {
            List {
                ForEach(vm.playlists) { pl in
                    NavigationLink {
                        PlaylistDetailView(playlistId: pl.id)
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkView(urlString: pl.coverUrl, size: 50, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pl.name).font(.subheadline.weight(.bold)).foregroundStyle(p.textPrimary)
                                Text("\(pl.tracks.count) titres").font(.caption).foregroundStyle(p.textSecondary)
                            }
                        }
                    }
                    .listRowBackground(p.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(p.canvas.ignoresSafeArea())
            .navigationTitle("Playlists")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        Button { activeSheet = .importPlaylist } label: {
                            Image(systemName: "square.and.arrow.down")
                        }
                        Button { showCreateAlert = true } label: {
                            Image(systemName: "plus")
                        }
                    }
                }
            }
            .alert(vm.isEnglish ? "New playlist" : "Nouvelle playlist", isPresented: $showCreateAlert) {
                TextField(vm.isEnglish ? "Name" : "Nom", text: $newName)
                Button(vm.isEnglish ? "Cancel" : "Annuler", role: .cancel) { newName = "" }
                Button(vm.isEnglish ? "Create" : "Créer") {
                    vm.createPlaylist(name: newName)
                    newName = ""
                }
            }
        }
    }
}

public struct PlaylistDetailView: View {
    let playlistId: String
    @EnvironmentObject var vm: MarvinViewModel
    @State private var suggestions: [TrackItem] = []
    @State private var suggPage: Int = 0

    private var playlist: UserPlaylist? {
        vm.playlists.first(where: { $0.id == playlistId })
    }

    public var body: some View {
        let p = vm.palette
        ScrollView {
            if let pl = playlist {
                let excluded = vm.settings.excludedTastePlaylistIds.contains(pl.id)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        ArtworkView(urlString: pl.coverUrl, size: 80, cornerRadius: 12)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(pl.name).font(.title2.bold()).foregroundStyle(p.textPrimary)
                            Text("\(pl.tracks.count) titres").font(.caption).foregroundStyle(p.textSecondary)
                            HStack(spacing: 8) {
                                if let first = pl.tracks.first {
                                    Button { vm.play(track: first, in: pl.tracks) } label: {
                                        Label("Lire", systemImage: "play.fill")
                                            .font(.caption.weight(.bold))
                                            .padding(.horizontal, 14).padding(.vertical, 7)
                                            .background(p.accent).foregroundStyle(.black).clipShape(Capsule())
                                    }
                                }
                                Button {
                                    vm.toggleExcludeFromTaste(playlistId: pl.id)
                                } label: {
                                    Text(excluded ? "Exclue des goûts" : "Exclure des goûts")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10).padding(.vertical, 7)
                                        .background(excluded ? p.accent.opacity(0.2) : p.surface)
                                        .foregroundStyle(excluded ? p.accent : p.textSecondary)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }

                    if pl.tracks.isEmpty {
                        Text("Aucun titre dans cette playlist.").font(.subheadline).foregroundStyle(p.textMuted).padding(.vertical, 12)
                    } else {
                        ForEach(pl.tracks) { tr in
                            HStack {
                                TrackRowView(track: tr, context: pl.tracks)
                                Button { vm.removeTrack(matchKey: tr.matchKey, fromPlaylist: pl.id) } label: {
                                    Image(systemName: "minus.circle").foregroundStyle(p.error)
                                }
                            }
                        }
                    }

                    // Enrichir ma playlist (Titres recommandés)
                    Divider().overlay(p.textMuted.opacity(0.25)).padding(.vertical, 8)
                    HStack {
                        Text(vm.isEnglish ? "Recommended tracks" : "Titres recommandés")
                            .font(.headline.bold()).foregroundStyle(p.textPrimary)
                        Spacer()
                        Button {
                            suggPage += 1
                            Task { await reloadSuggestions(pl) }
                        } label: {
                            Text(vm.isEnglish ? "Refresh" : "Actualiser").font(.caption.weight(.semibold)).foregroundStyle(p.accent)
                        }
                    }
                    ForEach(suggestions) { s in
                        HStack(spacing: 10) {
                            ArtworkView(urlString: s.thumbnailUrl, size: 42, cornerRadius: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary).lineLimit(1)
                                Text(s.artist).font(.caption).foregroundStyle(p.textSecondary).lineLimit(1)
                            }
                            Spacer()
                            Button {
                                vm.addTrack(s, toPlaylist: pl.id)
                                suggestions.removeAll { $0.matchKey == s.matchKey }
                            } label: {
                                Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(p.accent)
                            }
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 130)
                .task { await reloadSuggestions(pl) }
            }
        }
        .background(p.canvas.ignoresSafeArea())
        .navigationTitle(playlist?.name ?? "Playlist")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func reloadSuggestions(_ pl: UserPlaylist) async {
        suggestions = await CatalogEngine.shared.fetchSuggestionsForPlaylist(pl.tracks, hideExplicit: vm.settings.hideExplicit, pageSeed: suggPage)
    }
}

// MARK: - Tab 4: Library / Bibliothèque
public struct LibraryTabView: View {
    @EnvironmentObject var vm: MarvinViewModel
    @Binding var activeSheet: ActiveSheet?

    public var body: some View {
        let p = vm.palette
        let cacheMb = Double(SmartOfflineCache.shared.totalBytes()) / (1024.0 * 1024.0)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Storage & Offline Summary
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Hors ligne & Cache").font(.headline.bold()).foregroundStyle(p.textPrimary)
                            Spacer()
                            Text(String(format: "%.1f Mo / %d Mo", cacheMb, vm.settings.smartOfflineBudgetMb))
                                .font(.caption.monospacedDigit()).foregroundStyle(p.accent)
                        }
                        Text("\(SmartOfflineCache.shared.cachedCount()) titres prêts sans connexion")
                            .font(.caption).foregroundStyle(p.textSecondary)
                        HStack(spacing: 10) {
                            Button { activeSheet = .wrapped } label: {
                                Label("Rétrospective", systemImage: "chart.bar.fill")
                                    .font(.caption.weight(.bold)).padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(p.accent).foregroundStyle(.black).clipShape(Capsule())
                            }
                            Button {
                                SmartOfflineCache.shared.clear()
                                vm.showToast("Cache audio vidé")
                            } label: {
                                Text("Vider le cache")
                                    .font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(p.recessed).foregroundStyle(p.textSecondary).clipShape(Capsule())
                            }
                        }
                    }
                    .padding(14)
                    .background(p.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                    if !vm.favoriteRadios.isEmpty {
                        Text("Radios favorites").font(.headline.bold()).foregroundStyle(p.textPrimary)
                        ForEach(vm.favoriteRadios) { st in
                            Button {
                                let tr = st.toTrackItem()
                                vm.play(track: tr, in: [tr])
                            } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(st.name).font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary)
                                        Text("\(st.category) · \(st.country)").font(.caption).foregroundStyle(p.textSecondary)
                                    }
                                    Spacer()
                                    Text("DIRECT").font(.caption2.weight(.heavy)).padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(p.error.opacity(0.2)).foregroundStyle(p.error).clipShape(Capsule())
                                }
                                .padding(12).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }

                    if !vm.followedArtists.isEmpty {
                        Text("Artistes suivis (\(vm.followedArtists.count))").font(.headline.bold()).foregroundStyle(p.textPrimary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(vm.followedArtists) { a in
                                    NavigationLink {
                                        ArtistDetailView(artistId: a.id, fallbackName: a.name)
                                    } label: {
                                        VStack(spacing: 6) {
                                            ArtworkView(urlString: a.pictureUrl, size: 68, cornerRadius: 34)
                                            Text(a.name).font(.caption.weight(.semibold)).foregroundStyle(p.textPrimary).lineLimit(1)
                                        }.frame(width: 74)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 130)
            }
            .background(p.canvas.ignoresSafeArea())
            .navigationTitle(vm.isEnglish ? "Library" : "Bibliothèque")
        }
    }
}
