import SwiftUI
import UIKit

// MARK: - 1. Live Radios & Podcasts Sheet
public struct RadioPodcastSheet: View {
    @EnvironmentObject var vm: MarvinViewModel
    @State private var tab = 0
    @State private var radioQuery = ""
    @State private var stations: [RadioStation] = RadioPodcastEngine.curatedStations
    @State private var podQuery = ""
    @State private var shows: [PodcastShow] = []
    @State private var selectedShow: PodcastShow? = nil
    @State private var episodes: [PodcastEpisode] = []

    public var body: some View {
        let p = vm.palette
        NavigationStack {
            VStack(spacing: 12) {
                Picker("", selection: $tab) {
                    Text("Radios en direct").tag(0)
                    Text("Podcasts").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if tab == 0 {
                    HStack {
                        TextField("Rechercher une station…", text: $radioQuery)
                            .padding(10).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 10))
                            .onSubmit { Task { stations = await RadioPodcastEngine.searchRadios(query: radioQuery) } }
                        Button("OK") { Task { stations = await RadioPodcastEngine.searchRadios(query: radioQuery) } }
                            .buttonStyle(.borderedProminent).tint(p.accent)
                    }.padding(.horizontal)

                    List(stations) { st in
                        HStack {
                            Button {
                                let tr = st.toTrackItem()
                                vm.play(track: tr, in: [tr])
                                vm.showToast("\(st.name) en direct")
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(st.name).font(.subheadline.weight(.bold)).foregroundStyle(p.textPrimary)
                                    Text("\(st.category) · \(st.country) · \(st.bitrateKbps) kbps").font(.caption).foregroundStyle(p.textSecondary)
                                }
                            }
                            Spacer()
                            Button { vm.toggleFavoriteRadio(st) } label: {
                                Image(systemName: vm.favoriteRadios.contains(where: { $0.id == st.id }) ? "star.fill" : "star")
                                    .foregroundStyle(p.accent)
                            }.buttonStyle(.plain)
                        }
                        .listRowBackground(p.surface)
                    }
                    .scrollContentBackground(.hidden)
                } else if let show = selectedShow {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Button("← Retour") { selectedShow = nil; episodes = [] }.foregroundStyle(p.accent)
                            Spacer()
                            let isSub = vm.podcastSubs.contains(where: { $0.id == show.id })
                            Button(isSub ? "Abonné" : "S'abonner") { vm.toggleSubscribePodcast(show) }
                                .buttonStyle(.borderedProminent).tint(p.accent)
                        }.padding(.horizontal)
                        List(episodes) { ep in
                            Button {
                                let tr = ep.toTrackItem()
                                vm.play(track: tr, in: [tr])
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(ep.title).font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary)
                                    Text(ep.pubDate).font(.caption).foregroundStyle(p.textSecondary)
                                }
                            }.listRowBackground(p.surface)
                        }
                        .scrollContentBackground(.hidden)
                    }
                } else {
                    HStack {
                        TextField("Rechercher un podcast…", text: $podQuery)
                            .padding(10).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 10))
                            .onSubmit { Task { shows = await RadioPodcastEngine.searchPodcasts(query: podQuery) } }
                        Button("OK") { Task { shows = await RadioPodcastEngine.searchPodcasts(query: podQuery) } }
                            .buttonStyle(.borderedProminent).tint(p.accent)
                    }.padding(.horizontal)

                    List(shows) { s in
                        Button {
                            selectedShow = s
                            Task { episodes = await RadioPodcastEngine.fetchEpisodes(for: s) }
                        } label: {
                            HStack(spacing: 10) {
                                ArtworkView(urlString: s.artworkUrl, size: 46, cornerRadius: 8)
                                VStack(alignment: .leading) {
                                    Text(s.title).font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary).lineLimit(1)
                                    Text(s.author).font(.caption).foregroundStyle(p.textSecondary).lineLimit(1)
                                }
                            }
                        }.listRowBackground(p.surface)
                    }
                    .scrollContentBackground(.hidden)
                    .task { if shows.isEmpty { shows = await RadioPodcastEngine.loadTopPodcasts() } }
                }
            }
            .background(p.canvas.ignoresSafeArea())
            .navigationTitle("Radios & Podcasts")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - 2. New Releases Sheet
public struct NewReleasesSheet: View {
    @EnvironmentObject var vm: MarvinViewModel
    @State private var releases: [AlbumSummary] = []
    @State private var loading = true

    public var body: some View {
        let p = vm.palette
        NavigationStack {
            ScrollView {
                if vm.followedArtists.isEmpty {
                    Text("Suivez des artistes depuis l'onglet Explorer pour retrouver leurs dernières sorties ici.")
                        .foregroundStyle(p.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(32)
                } else if loading {
                    ProgressView().padding(.top, 50)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                        ForEach(releases) { alb in
                            NavigationLink { AlbumDetailView(album: alb) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ArtworkView(urlString: alb.coverUrl, size: 155, cornerRadius: 12)
                                    Text(alb.title).font(.subheadline.weight(.bold)).foregroundStyle(p.textPrimary).lineLimit(1)
                                    Text("\(alb.artistName) · \(String(alb.releaseDate.prefix(10)))")
                                        .font(.caption).foregroundStyle(p.textSecondary).lineLimit(1)
                                }
                            }.buttonStyle(.plain)
                        }
                    }.padding(16)
                }
            }
            .background(p.canvas.ignoresSafeArea())
            .navigationTitle("Nouvelles sorties")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                var all: [AlbumSummary] = []
                for f in vm.followedArtists.prefix(10) {
                    if let prof = await CatalogEngine.shared.fetchArtistProfile(artistId: f.id) {
                        all += prof.albums.prefix(4)
                    }
                }
                releases = all.sorted { $0.releaseDate > $1.releaseDate }
                loading = false
            }
        }
    }
}

// MARK: - 3. Blind Test Sheet (Solo QCM & Party Mode)
public struct BlindTestSheet: View {
    @EnvironmentObject var vm: MarvinViewModel
    @State private var partyMode = false
    @State private var rounds: [BlindTestRound] = []
    @State private var roundIdx = 0
    @State private var revealed = false
    @State private var selectedChoice: Int? = nil
    @State private var score = 0
    @State private var streak = 0
    @State private var players: [(String, Int)] = [("Joueur 1", 0), ("Joueur 2", 0)]
    @State private var roundStart = Date()
    @State private var finished = false

    public var body: some View {
        let p = vm.palette
        NavigationStack {
            VStack(spacing: 16) {
                if rounds.isEmpty {
                    Picker("Mode", selection: $partyMode) {
                        Text("Solo QCM").tag(false)
                        Text("Soirée").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    if partyMode {
                        HStack {
                            ForEach(players.indices, id: \.self) { i in
                                Text(players[i].0).font(.caption.weight(.bold)).padding(8).background(p.surface).clipShape(Capsule())
                            }
                            if players.count < 6 {
                                Button("+ Joueur") { players.append(("Joueur \(players.count + 1)", 0)) }
                                    .font(.caption.weight(.bold)).foregroundStyle(p.accent)
                            }
                        }
                    }

                    Button {
                        startGame()
                    } label: {
                        Text("Lancer la partie (10 manches)")
                            .font(.headline).frame(maxWidth: .infinity).padding()
                            .background(p.accent).foregroundStyle(.black).clipShape(RoundedRectangle(cornerRadius: 14))
                    }.padding(.horizontal)
                } else if finished {
                    Text("Partie terminée").font(.title2.bold()).foregroundStyle(p.textPrimary)
                    if partyMode {
                        ForEach(players.sorted(by: { $0.1 > $1.1 }), id: \.0) { pl in
                            HStack {
                                Text(pl.0).foregroundStyle(p.textPrimary)
                                Spacer()
                                Text("\(pl.1) pts").font(.headline.monospacedDigit()).foregroundStyle(p.accent)
                            }.padding(.horizontal, 24)
                        }
                    } else {
                        Text("\(score) pts").font(.system(size: 44, weight: .heavy)).foregroundStyle(p.accent)
                    }
                    Button("Rejouer") { rounds = []; finished = false }
                        .buttonStyle(.borderedProminent).tint(p.accent)
                } else {
                    let r = rounds[roundIdx]
                    HStack {
                        Text("Manche \(roundIdx + 1)/\(rounds.count)").font(.caption.monospacedDigit()).foregroundStyle(p.textSecondary)
                        Spacer()
                        if !partyMode {
                            Text("\(score) pts · Série \(streak)").font(.caption.weight(.bold)).foregroundStyle(p.accent)
                        }
                    }.padding(.horizontal)

                    if revealed {
                        HStack(spacing: 12) {
                            ArtworkView(urlString: r.answerTrack.thumbnailUrl, size: 64, cornerRadius: 10)
                            VStack(alignment: .leading) {
                                Text(r.answerTrack.title).font(.headline).foregroundStyle(p.textPrimary)
                                Text(r.answerTrack.artist).font(.subheadline).foregroundStyle(p.textSecondary)
                            }
                        }.padding().frame(maxWidth: .infinity, alignment: .leading).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 14)).padding(.horizontal)
                    }

                    if !partyMode {
                        ForEach(Array(r.choices.enumerated()), id: \.offset) { idx, c in
                            let bg: Color = {
                                guard revealed else { return p.surface }
                                if idx == r.correctChoiceIndex { return p.success.opacity(0.28) }
                                if idx == selectedChoice { return p.error.opacity(0.28) }
                                return p.surface
                            }()
                            Button {
                                guard !revealed else { return }
                                selectedChoice = idx
                                revealed = true
                                let ok = idx == r.correctChoiceIndex
                                let elapsed = Int(Date().timeIntervalSince(roundStart) * 1000)
                                let pts = BlindTestEngine.computePoints(correct: ok, elapsedMs: elapsed, streakBefore: streak)
                                if ok { score += pts; streak += 1 } else { streak = 0 }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(c.title).font(.subheadline.weight(.bold)).foregroundStyle(p.textPrimary)
                                    Text(c.artist).font(.caption).foregroundStyle(p.textSecondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                                .background(bg).clipShape(RoundedRectangle(cornerRadius: 12))
                            }.padding(.horizontal)
                        }
                    } else if !revealed {
                        Button("Révéler la réponse") { revealed = true }
                            .buttonStyle(.borderedProminent).tint(p.accent)
                    } else {
                        Text("Attribuer +100 pts :").font(.caption).foregroundStyle(p.textSecondary)
                        HStack {
                            ForEach(players.indices, id: \.self) { pi in
                                Button(players[pi].0) {
                                    players[pi].1 += 100
                                    advanceRound()
                                }.buttonStyle(.bordered).tint(p.accent)
                            }
                        }
                    }

                    if revealed {
                        Button(roundIdx + 1 < rounds.count ? "Manche suivante" : "Voir le résultat") {
                            advanceRound()
                        }
                        .buttonStyle(.borderedProminent).tint(p.accent)
                    }
                }
                Spacer()
            }
            .padding(.top, 16)
            .background(p.canvas.ignoresSafeArea())
            .navigationTitle("Blind Test")
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear { vm.stopBlindTestAudio() }
        }
    }

    private func startGame() {
        let pool = vm.playlists.flatMap(\.tracks) + vm.trendingTracks + vm.stats.recentTracks
        let built = BlindTestEngine.buildRounds(pool: pool, roundCount: 10)
        guard !built.isEmpty else {
            vm.showToast("Ajoutez au moins 4 titres pour jouer")
            return
        }
        rounds = built
        roundIdx = 0; score = 0; streak = 0; finished = false; revealed = false; selectedChoice = nil
        players = players.map { ($0.0, 0) }
        roundStart = Date()
        vm.playBlindTestTrack(built[0].answerTrack)
    }

    private func advanceRound() {
        if roundIdx + 1 < rounds.count {
            roundIdx += 1; revealed = false; selectedChoice = nil; roundStart = Date()
            vm.playBlindTestTrack(rounds[roundIdx].answerTrack)
        } else {
            vm.stopBlindTestAudio()
            finished = true
        }
    }
}

// MARK: - 4. Wrapped / Rétrospective Sheet
public struct WrappedSheet: View {
    @EnvironmentObject var vm: MarvinViewModel

    public var body: some View {
        let p = vm.palette
        let hours = Double(vm.stats.totalListeningSec) / 3600.0
        let topArtists = vm.stats.artistPlays.sorted { $0.value > $1.value }.prefix(6)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        kpi(String(format: "%.1f h", hours), "Temps d'écoute", p)
                        kpi("\(vm.stats.totalPlays)", "Lectures", p)
                        kpi("\(vm.playlists.first(where: { $0.isFavorites })?.tracks.count ?? 0)", "Titres likés", p)
                        kpi("\(vm.followedArtists.count)", "Artistes suivis", p)
                    }
                    Text("Top Artistes").font(.headline.bold()).foregroundStyle(p.textPrimary)
                    ForEach(Array(topArtists.enumerated()), id: \.offset) { idx, pair in
                        HStack {
                            Text("#\(idx + 1)").font(.caption.monospacedDigit()).foregroundStyle(p.accent)
                            Text(pair.key).font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary)
                            Spacer()
                            Text("\(pair.value)").font(.caption.monospacedDigit()).foregroundStyle(p.textSecondary)
                        }.padding(12).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }.padding(16)
            }
            .background(p.canvas.ignoresSafeArea())
            .navigationTitle("Rétrospective")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func kpi(_ val: String, _ label: String, _ p: MarvinThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(val).font(.title2.bold().monospacedDigit()).foregroundStyle(p.accent)
            Text(label).font(.caption).foregroundStyle(p.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - 5. BLE Nearby Jam Sheet (100% Interoperable with Android MARVIN v15.0.0!)
public struct JamSheet: View {
    @EnvironmentObject var vm: MarvinViewModel
    @State private var tab = 0
    @State private var sharedControls = false
    @State private var guestSearch = ""
    @State private var guestResults: [TrackItem] = []

    public var body: some View {
        let p = vm.palette
        NavigationStack {
            VStack(spacing: 14) {
                Picker("", selection: $tab) {
                    Text("Héberger").tag(0)
                    Text("À proximité").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if tab == 0 {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Session Jam à proximité (Bluetooth)")
                                .font(.headline).foregroundStyle(p.textPrimary)
                            Text("Compatible iPhone & Android sans Wi-Fi commun. Les appareils MARVIN proches détectent automatiquement votre session.")
                                .font(.caption).foregroundStyle(p.textSecondary)

                            Toggle("Contrôle partagé (Pause / Suivant)", isOn: $sharedControls)
                                .tint(p.accent)
                                .onChange(of: sharedControls) { val in
                                    vm.bleJam.hostSharedControls = val
                                    vm.bleJam.broadcastHostState()
                                }

                            if vm.bleJam.isHosting {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Code : \(vm.bleJam.hostShortCode)")
                                        .font(.title3.bold().monospaced()).foregroundStyle(p.accent)
                                    Text(vm.bleJam.hostStatusText).font(.caption).foregroundStyle(p.success)
                                    if !vm.bleJam.hostGuests.isEmpty {
                                        Text("Invités : \(vm.bleJam.hostGuests.joined(separator: ", "))")
                                            .font(.caption).foregroundStyle(p.textPrimary)
                                    }
                                    if vm.wifiJam.isRunning, let qr = vm.wifiJam.qrImage {
                                        Divider().overlay(p.textMuted.opacity(0.25))
                                        Text("QR Code Wi-Fi (invités sans l'app)").font(.caption.weight(.bold)).foregroundStyle(p.textSecondary)
                                        HStack {
                                            Spacer()
                                            Image(uiImage: qr)
                                                .interpolation(.none)
                                                .resizable()
                                                .scaledToFit()
                                                .frame(width: 170, height: 170)
                                                .padding(8)
                                                .background(Color.white)
                                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                            Spacer()
                                        }
                                        Text(vm.wifiJam.joinUrl).font(.caption2.monospaced()).foregroundStyle(p.textMuted)
                                    }
                                }
                                .padding().frame(maxWidth: .infinity, alignment: .leading)
                                .background(p.surface).clipShape(RoundedRectangle(cornerRadius: 14))

                                Button("Arrêter la Session Jam") { vm.stopFullJamHosting() }
                                    .frame(maxWidth: .infinity).padding()
                                    .background(p.error.opacity(0.2)).foregroundStyle(p.error).clipShape(RoundedRectangle(cornerRadius: 12))
                            } else {
                                Button("Démarrer la Session Jam") {
                                    vm.startFullJamHosting(sharedControls: sharedControls)
                                }
                                .frame(maxWidth: .infinity).padding()
                                .background(p.accent).foregroundStyle(.black).font(.headline).clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }.padding()
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if let connected = vm.bleJam.connectedHostName {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text("Connecté à \(connected)").font(.headline).foregroundStyle(p.success)
                                        Spacer()
                                        Button("Quitter") { vm.bleJam.stopGuestConnection() }.foregroundStyle(p.error)
                                    }
                                    if let rs = vm.bleJam.remoteState {
                                        if let cur = rs.currentTrack {
                                            Text("En lecture : \(cur.title) — \(cur.artist)")
                                                .font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary)
                                        }
                                        if rs.sharedControls {
                                            HStack(spacing: 16) {
                                                Button("Précédent") { vm.bleJam.sendGuestControl("prev") }
                                                Button(rs.isPlaying ? "Pause" : "Lire") { vm.bleJam.sendGuestControl("toggle") }
                                                Button("Suivant") { vm.bleJam.sendGuestControl("next") }
                                            }.buttonStyle(.bordered).tint(p.accent)
                                        }
                                    }
                                }.padding().background(p.surface).clipShape(RoundedRectangle(cornerRadius: 14))

                                HStack {
                                    TextField("Ajouter un titre à la file…", text: $guestSearch)
                                        .padding(10).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 10))
                                    Button("OK") {
                                        Task {
                                            guestResults = await CatalogEngine.shared.searchUnified(query: guestSearch, hideExplicit: vm.settings.hideExplicit).tracks
                                        }
                                    }.buttonStyle(.borderedProminent).tint(p.accent)
                                }
                                ForEach(guestResults.prefix(8)) { tr in
                                    HStack {
                                        VStack(alignment: .leading) {
                                            Text(tr.title).font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary).lineLimit(1)
                                            Text(tr.artist).font(.caption).foregroundStyle(p.textSecondary).lineLimit(1)
                                        }
                                        Spacer()
                                        Button("+ Jam") {
                                            vm.bleJam.sendGuestAddTrack(tr)
                                            vm.showToast("Envoyé à \(connected)")
                                        }.buttonStyle(.borderedProminent).tint(p.accent)
                                    }
                                }
                            } else {
                                Button(vm.bleJam.isScanning ? "Recherche en cours…" : "Scanner les sessions proches") {
                                    vm.bleJam.startScanning()
                                }
                                .frame(maxWidth: .infinity).padding()
                                .background(p.accent).foregroundStyle(.black).font(.headline).clipShape(RoundedRectangle(cornerRadius: 12))

                                if !vm.bleJam.guestStatusText.isEmpty {
                                    Text(vm.bleJam.guestStatusText).font(.caption).foregroundStyle(p.textSecondary)
                                }
                                ForEach(vm.bleJam.discoveredHosts) { host in
                                    Button {
                                        let nick = vm.settings.accountPseudo.isEmpty ? UIDevice.current.name : vm.settings.accountPseudo
                                        vm.bleJam.connectToHost(host, nickname: nick)
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading) {
                                                Text(host.hostName).font(.subheadline.weight(.bold)).foregroundStyle(p.textPrimary)
                                                Text("Code \(host.shortCode) · Signal \(host.rssi) dBm").font(.caption).foregroundStyle(p.textSecondary)
                                            }
                                            Spacer()
                                            Text("Rejoindre").font(.caption.weight(.bold)).foregroundStyle(p.accent)
                                        }.padding().background(p.surface).clipShape(RoundedRectangle(cornerRadius: 12))
                                    }
                                }
                            }
                        }.padding()
                    }
                }
            }
            .background(p.canvas.ignoresSafeArea())
            .navigationTitle("Session Jam")
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear { vm.bleJam.stopScanning() }
        }
    }
}

// MARK: - 6. Settings Sheet (22 Studio Themes, FR/EN, Smart Offline, Explicit, Intro Skip, Cloud Sync)
public struct SettingsSheet: View {
    @EnvironmentObject var vm: MarvinViewModel
    @State private var syncPseudo = ""
    @State private var syncPassword = ""
    @State private var syncing = false

    public var body: some View {
        let p = vm.palette
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // 22 Studio Themes Gallery
                    Text(vm.isEnglish ? "Studio Themes (22)" : "Thèmes Studio (22)").font(.headline.bold()).foregroundStyle(p.textPrimary)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(MarvinTheme.allCases) { theme in
                            let tp = theme.palette
                            let active = vm.settings.theme == theme
                            Button {
                                vm.updateSettings { $0.theme = theme }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 5) {
                                        Circle().fill(tp.canvas).frame(width: 14, height: 14).overlay(Circle().stroke(.gray.opacity(0.4)))
                                        Circle().fill(tp.surface).frame(width: 14, height: 14).overlay(Circle().stroke(.gray.opacity(0.4)))
                                        Circle().fill(tp.accent).frame(width: 14, height: 14)
                                        Spacer()
                                        if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(p.accent) }
                                    }
                                    Text(theme.label(en: vm.isEnglish)).font(.caption.weight(.bold)).foregroundStyle(p.textPrimary).lineLimit(1)
                                    Text(theme.tagline(en: vm.isEnglish)).font(.caption2).foregroundStyle(p.textMuted).lineLimit(1)
                                }
                                .padding(10)
                                .background(p.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? p.accent : Color.clear, lineWidth: 1.5))
                            }.buttonStyle(.plain)
                        }
                    }

                    // Language
                    VStack(alignment: .leading, spacing: 8) {
                        Text(vm.isEnglish ? "Language" : "Langue").font(.headline.bold()).foregroundStyle(p.textPrimary)
                        Picker("", selection: Binding(
                            get: { vm.settings.language },
                            set: { val in vm.updateSettings { $0.language = val } }
                        )) {
                            ForEach(AppLanguage.allCases) { l in Text(l.label).tag(l) }
                        }.pickerStyle(.segmented)
                    }

                    // Playback & Filtering
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Lecture & Filtrage").font(.headline.bold()).foregroundStyle(p.textPrimary)
                        Toggle("Clips vidéo portrait en fond", isOn: Binding(get: { vm.settings.canvasVideoEnabled }, set: { v in vm.updateSettings { $0.canvasVideoEnabled = v } })).tint(p.accent)
                        Toggle("Mode hors ligne", isOn: Binding(get: { vm.settings.offlineMode }, set: { v in vm.updateSettings { $0.offlineMode = v } })).tint(p.accent)
                        Toggle("Masquer le contenu explicite", isOn: Binding(get: { vm.settings.hideExplicit }, set: { v in vm.updateSettings { $0.hideExplicit = v } })).tint(p.accent)
                        Toggle("Saut d'intro intelligent", isOn: Binding(get: { vm.settings.introSkipEnabled }, set: { v in vm.updateSettings { $0.introSkipEnabled = v } })).tint(p.accent)
                        Picker("Mode intro", selection: Binding(get: { vm.settings.introSkipMode }, set: { v in vm.updateSettings { $0.introSkipMode = v } })) {
                            ForEach(IntroSkipMode.allCases) { m in Text(m.label(en: vm.isEnglish)).tag(m) }
                        }.pickerStyle(.segmented)
                    }

                    // Smart Offline Budget
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Hors ligne automatique").font(.headline.bold()).foregroundStyle(p.textPrimary)
                        HStack(spacing: 6) {
                            ForEach([0, 500, 1000, 2000, 5000], id: \.self) { mb in
                                let active = vm.settings.smartOfflineBudgetMb == mb
                                Button {
                                    vm.updateSettings { $0.smartOfflineBudgetMb = mb }
                                } label: {
                                    Text(mb == 0 ? "Off" : (mb >= 1000 ? "\(mb / 1000) Go" : "\(mb) Mo"))
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 10).padding(.vertical, 8)
                                        .background(active ? p.accent : p.surface)
                                        .foregroundStyle(active ? .black : p.textPrimary)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }

                    // Bidirectional Cloud Account Sync (Create, Login, Pull & Push Android / Windows / iOS)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Compte MARVIN (Synchro Android, PC & iPhone)").font(.headline.bold()).foregroundStyle(p.textPrimary)
                        if !vm.settings.accountPseudo.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Connecté : \(vm.settings.accountPseudo)").font(.subheadline.weight(.bold)).foregroundStyle(p.success)
                                if let code = vm.lastRecoveryCode {
                                    Text("Code de secours : \(code)").font(.caption.monospaced()).foregroundStyle(p.accent)
                                }
                                HStack(spacing: 8) {
                                    Button {
                                        syncing = true
                                        Task {
                                            let ok = await vm.pushCloudAccountNow()
                                            syncing = false
                                            vm.showToast(ok ? "Playlists envoyées sur tous vos appareils" : "Échec de synchronisation")
                                        }
                                    } label: {
                                        Text(syncing ? "Envoi…" : "Synchroniser (Push)")
                                            .font(.caption.weight(.bold)).frame(maxWidth: .infinity).padding(10)
                                            .background(p.accent).foregroundStyle(.black).clipShape(RoundedRectangle(cornerRadius: 10))
                                    }.disabled(syncing)
                                    Button("Déconnexion") { vm.logoutCloudAccount() }
                                        .font(.caption.weight(.bold)).padding(10)
                                        .background(p.error.opacity(0.2)).foregroundStyle(p.error).clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                            }
                            .padding(12).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 12))
                        } else {
                            TextField("Pseudo", text: $syncPseudo)
                                .textInputAutocapitalization(.never)
                                .padding(10).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 10))
                            SecureField("Mot de passe", text: $syncPassword)
                                .padding(10).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 10))
                            HStack(spacing: 8) {
                                Button {
                                    syncing = true
                                    Task {
                                        let ok = await vm.syncCloudAccount(pseudo: syncPseudo, password: syncPassword)
                                        syncing = false
                                        vm.showToast(ok ? "Compte synchronisé !" : "Compte introuvable ou mot de passe incorrect")
                                    }
                                } label: {
                                    Text(syncing ? "…" : "Se connecter")
                                        .font(.subheadline.weight(.bold)).frame(maxWidth: .infinity).padding(11)
                                        .background(p.accent).foregroundStyle(.black).clipShape(RoundedRectangle(cornerRadius: 10))
                                }.disabled(syncing || syncPseudo.isEmpty || syncPassword.isEmpty)

                                Button {
                                    syncing = true
                                    Task {
                                        let ok = await vm.createCloudAccount(pseudo: syncPseudo, password: syncPassword)
                                        syncing = false
                                        vm.showToast(ok ? "Compte créé et synchronisé !" : "Impossible de créer le compte")
                                    }
                                } label: {
                                    Text("Créer")
                                        .font(.subheadline.weight(.bold)).padding(.horizontal, 18).padding(.vertical, 11)
                                        .background(p.surface).foregroundStyle(p.textPrimary).clipShape(RoundedRectangle(cornerRadius: 10))
                                }.disabled(syncing || syncPseudo.count < 3 || syncPassword.count < 6)
                            }
                        }
                    }

                    Text("MARVIN v15.0.0 · iOS Native")
                        .font(.caption).foregroundStyle(p.textMuted).frame(maxWidth: .infinity, alignment: .center).padding(.top, 8)
                }
                .padding(16)
            }
            .background(p.canvas.ignoresSafeArea())
            .navigationTitle(vm.isEnglish ? "Settings" : "Réglages")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
