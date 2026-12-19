import AVFoundation
import SwiftUI

// MARK: - Looping Muted Portrait Canvas Video Background (NowPlayingSheet)
public struct CanvasVideoPlayerView: UIViewRepresentable {
    let url: URL

    public func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        let item = AVPlayerItem(url: url)
        let queuePlayer = AVQueuePlayer(playerItem: item)
        queuePlayer.isMuted = true
        queuePlayer.actionAtItemEnd = .none
        let looper = AVPlayerLooper(player: queuePlayer, templateItem: item)
        context.coordinator.looper = looper
        context.coordinator.player = queuePlayer
        view.playerLayer.player = queuePlayer
        view.playerLayer.videoGravity = .resizeAspectFill
        queuePlayer.play()
        return view
    }

    public func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {}

    public static func dismantleUIView(_ uiView: PlayerLayerUIView, coordinator: Coordinator) {
        coordinator.player?.pause()
        coordinator.looper?.disableLooping()
        coordinator.player = nil
        coordinator.looper = nil
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public final class Coordinator {
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
    }

    public final class PlayerLayerUIView: UIView {
        public override class var layerClass: AnyClass { AVPlayerLayer.self }
        public var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

// MARK: - Full-Screen Driving Mode (OLED High-Contrast + Direct Search Relevance List)
public struct DrivingModeSheet: View {
    @EnvironmentObject var vm: MarvinViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var searchOpen = false
    @State private var query = ""
    @State private var results: [TrackItem] = []
    @State private var searching = false

    public var body: some View {
        let p = vm.palette
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 22) {
                HStack {
                    Label("MODE CONDUITE", systemImage: "car.fill")
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(p.accent)
                    Spacer()
                    Button {
                        searchOpen.toggle()
                    } label: {
                        Label(searchOpen ? "Lecteur" : "Rechercher", systemImage: searchOpen ? "play.circle.fill" : "magnifyingglass")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(Color.white.opacity(0.14)).foregroundStyle(.white).clipShape(Capsule())
                    }
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.title3.bold()).foregroundStyle(.white)
                            .frame(width: 44, height: 44).background(Color.white.opacity(0.14)).clipShape(Circle())
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)

                if searchOpen {
                    VStack(spacing: 12) {
                        HStack(spacing: 10) {
                            TextField("Titre ou artiste…", text: $query)
                                .font(.title3).foregroundStyle(.white)
                                .padding(14).background(Color.white.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 14))
                                .submitLabel(.search)
                                .onSubmit { runDrivingSearch() }
                            Button("OK") { runDrivingSearch() }
                                .font(.title3.bold()).padding(.horizontal, 20).padding(.vertical, 14)
                                .background(p.accent).foregroundStyle(.black).clipShape(RoundedRectangle(cornerRadius: 14))
                        }.padding(.horizontal, 18)

                        if searching {
                            ProgressView().tint(.white).padding()
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 10) {
                                    ForEach(results) { tr in
                                        Button {
                                            vm.play(track: tr, in: results)
                                            searchOpen = false
                                        } label: {
                                            HStack(spacing: 14) {
                                                ArtworkView(urlString: tr.thumbnailUrl, size: 58, cornerRadius: 10)
                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text(tr.title).font(.title3.bold()).foregroundStyle(.white).lineLimit(1)
                                                    Text(tr.artist).font(.subheadline).foregroundStyle(.gray).lineLimit(1)
                                                }
                                                Spacer()
                                                Image(systemName: "play.fill").font(.title2).foregroundStyle(p.accent)
                                            }
                                            .padding(12).background(Color.white.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 14))
                                        }.buttonStyle(.plain)
                                    }
                                }.padding(.horizontal, 18)
                            }
                        }
                    }
                } else if let tr = vm.currentTrack {
                    Spacer()
                    ArtworkView(urlString: tr.thumbnailUrl, size: 210, cornerRadius: 22)
                    VStack(spacing: 6) {
                        Text(vm.player.liveRadioNowPlaying ?? tr.title)
                            .font(.title.bold()).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2)
                        Text(tr.artist)
                            .font(.title3).foregroundStyle(.gray).lineLimit(1)
                    }.padding(.horizontal, 20)

                    Spacer()

                    // Oversized High-Contrast Car Controls
                    HStack(spacing: 24) {
                        Button { vm.playPrevious() } label: {
                            Image(systemName: "backward.fill").font(.system(size: 36)).foregroundStyle(.white)
                                .frame(width: 82, height: 82).background(Color.white.opacity(0.14)).clipShape(Circle())
                        }
                        Button { vm.player.togglePlayPause() } label: {
                            Image(systemName: vm.player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 44)).foregroundStyle(.black)
                                .frame(width: 108, height: 108).background(p.accent).clipShape(Circle())
                        }
                        Button { vm.playNext() } label: {
                            Image(systemName: "forward.fill").font(.system(size: 36)).foregroundStyle(.white)
                                .frame(width: 82, height: 82).background(Color.white.opacity(0.14)).clipShape(Circle())
                        }
                    }

                    HStack(spacing: 20) {
                        Button { vm.toggleFavorite(tr) } label: {
                            Label(vm.isFavorite(tr) ? "Liké" : "J'aime", systemImage: vm.isFavorite(tr) ? "heart.fill" : "heart")
                                .font(.headline).padding(.horizontal, 22).padding(.vertical, 14)
                                .background(vm.isFavorite(tr) ? p.accent.opacity(0.25) : Color.white.opacity(0.12))
                                .foregroundStyle(vm.isFavorite(tr) ? p.accent : .white)
                                .clipShape(Capsule())
                        }
                        Button { Task { await vm.launchFlow(mood: .myFlow) } } label: {
                            Label("Mon Flow", systemImage: "waveform")
                                .font(.headline).padding(.horizontal, 22).padding(.vertical, 14)
                                .background(Color.white.opacity(0.12)).foregroundStyle(.white).clipShape(Capsule())
                        }
                    }
                    .padding(.bottom, 26)
                } else {
                    Spacer()
                    Text("Aucune lecture en cours").font(.title2.bold()).foregroundStyle(.gray)
                    Button("Lancer Mon Flow") { Task { await vm.launchFlow(mood: .myFlow) } }
                        .font(.title3.bold()).padding(.horizontal, 28).padding(.vertical, 16)
                        .background(p.accent).foregroundStyle(.black).clipShape(Capsule())
                    Spacer()
                }
            }
        }
    }

    private func runDrivingSearch() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searching = true
        Task {
            // Local favorites/playlists matches first, then unified catalog by relevance
            let localMatches = vm.playlists.flatMap(\.tracks).filter {
                $0.title.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q)
            }
            let online = await CatalogEngine.shared.searchUnified(query: q, hideExplicit: vm.settings.hideExplicit).tracks
            var seen = Set<String>()
            results = (localMatches + online).filter { seen.insert($0.matchKey).inserted }
            searching = false
        }
    }
}

// MARK: - ShazamKit Audio Recognition Sheet
public struct AudioRecognitionSheet: View {
    @EnvironmentObject var vm: MarvinViewModel
    @StateObject private var recognizer = AudioRecognitionEngine()

    public var body: some View {
        let p = vm.palette
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                Button {
                    if recognizer.isListening {
                        recognizer.stopListening()
                    } else {
                        recognizer.startListening {
                            if vm.player.isPlaying { vm.player.pause() }
                        }
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(recognizer.isListening ? p.accent.opacity(0.24) : p.surface)
                            .frame(width: 170, height: 170)
                        Circle()
                            .stroke(p.accent, lineWidth: recognizer.isListening ? 4 : 2)
                            .frame(width: 150, height: 150)
                        Image(systemName: recognizer.isListening ? "waveform" : "mic.fill")
                            .font(.system(size: 52, weight: .bold))
                            .foregroundStyle(p.accent)
                    }
                }
                .buttonStyle(.plain)

                Text(recognizer.statusText.isEmpty ? "Touchez le micro pour identifier une musique autour de vous" : recognizer.statusText)
                    .font(.subheadline)
                    .foregroundStyle(p.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                if let song = recognizer.recognizedSong {
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            ArtworkView(urlString: song.artworkUrl, size: 60, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(song.title).font(.headline).foregroundStyle(p.textPrimary)
                                Text(song.artist).font(.subheadline).foregroundStyle(p.textSecondary)
                            }
                            Spacer()
                        }
                        if let tr = recognizer.matchedTrack {
                            HStack(spacing: 10) {
                                Button {
                                    vm.play(track: tr, in: [tr])
                                } label: {
                                    Label("Écouter", systemImage: "play.fill")
                                        .font(.subheadline.bold()).frame(maxWidth: .infinity).padding(11)
                                        .background(p.accent).foregroundStyle(.black).clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                Button {
                                    vm.toggleFavorite(tr)
                                    vm.showToast("Ajouté aux Titres likés")
                                } label: {
                                    Label("J'aime", systemImage: "heart.fill")
                                        .font(.subheadline.bold()).frame(maxWidth: .infinity).padding(11)
                                        .background(p.recessed).foregroundStyle(p.textPrimary).clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                            }
                        }
                    }
                    .padding(16).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 16)).padding(.horizontal, 16)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .background(p.canvas.ignoresSafeArea())
            .navigationTitle("Identifier un titre")
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear { recognizer.stopListening() }
        }
    }
}

// MARK: - Universal Playlist URL Importer Sheet
public struct PlaylistImportSheet: View {
    @EnvironmentObject var vm: MarvinViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var loading = false
    @State private var imported: ImportedPlaylistResult? = nil
    @State private var errorMsg = ""

    public var body: some View {
        let p = vm.palette
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Collez le lien public d'une playlist, d'un album ou d'un profil pour l'importer directement dans MARVIN.")
                    .font(.caption).foregroundStyle(p.textSecondary)

                HStack {
                    TextField("https://…", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12).background(p.surface).clipShape(RoundedRectangle(cornerRadius: 10))
                    Button(loading ? "…" : "Analyser") {
                        loading = true; errorMsg = ""; imported = nil
                        Task {
                            let res = await PlaylistImporterEngine.importFromUrl(urlText)
                            loading = false
                            if let res { imported = res }
                            else { errorMsg = "Aucun titre public trouvé sur ce lien." }
                        }
                    }
                    .disabled(loading || urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                    .buttonStyle(.borderedProminent).tint(p.accent)
                }

                if !errorMsg.isEmpty {
                    Text(errorMsg).font(.caption).foregroundStyle(p.error)
                }

                if let res = imported {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(res.title).font(.headline).foregroundStyle(p.textPrimary)
                                Text("\(res.tracks.count) titres détectés").font(.caption).foregroundStyle(p.accent)
                            }
                            Spacer()
                            Button("Importer") {
                                vm.importExternalPlaylist(name: res.title, tracks: res.tracks)
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent).tint(p.accent)
                        }
                        List(res.tracks) { tr in
                            HStack(spacing: 10) {
                                ArtworkView(urlString: tr.thumbnailUrl, size: 40, cornerRadius: 8)
                                VStack(alignment: .leading) {
                                    Text(tr.title).font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary).lineLimit(1)
                                    Text(tr.artist).font(.caption).foregroundStyle(p.textSecondary).lineLimit(1)
                                }
                            }.listRowBackground(p.surface)
                        }
                        .scrollContentBackground(.hidden)
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(p.canvas.ignoresSafeArea())
            .navigationTitle("Importer une playlist")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
