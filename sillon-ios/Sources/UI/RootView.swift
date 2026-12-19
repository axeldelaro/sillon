import SwiftUI

public enum ActiveSheet: String, Identifiable {
    case nowPlaying
    case radioPodcast
    case newReleases
    case blindTest
    case wrapped
    case jam
    case settings
    case recognize
    case importPlaylist
    public var id: String { rawValue }
}

public struct RootView: View {
    @EnvironmentObject var vm: MarvinViewModel
    @State private var selectedTab: Int = 0
    @State private var activeSheet: ActiveSheet? = nil
    @State private var showDrivingMode: Bool = false

    public var body: some View {
        let p = vm.palette
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                HomeTabView(activeSheet: $activeSheet, showDrivingMode: $showDrivingMode)
                    .tabItem { Label(vm.isEnglish ? "Home" : "Accueil", systemImage: "house.fill") }
                    .tag(0)

                ExploreTabView()
                    .tabItem { Label(vm.isEnglish ? "Explore" : "Explorer", systemImage: "magnifyingglass") }
                    .tag(1)

                PlaylistsTabView(activeSheet: $activeSheet)
                    .tabItem { Label("Playlists", systemImage: "music.note.list") }
                    .tag(2)

                LibraryTabView(activeSheet: $activeSheet)
                    .tabItem { Label(vm.isEnglish ? "Library" : "Bibliothèque", systemImage: "square.stack.fill") }
                    .tag(3)
            }
            .tint(p.accent)

            if let track = vm.currentTrack {
                MiniPlayerBar(track: track) {
                    activeSheet = .nowPlaying
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 56)
            }

            if let msg = vm.toastMessage {
                Text(msg)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(p.surface.opacity(0.95))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(p.accent.opacity(0.5), lineWidth: 1))
                    .shadow(radius: 8)
                    .padding(.bottom, vm.currentTrack == nil ? 70 : 126)
                    .transition(.opacity)
            }
        }
        .background(p.canvas.ignoresSafeArea())
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .nowPlaying: NowPlayingSheet()
            case .radioPodcast: RadioPodcastSheet()
            case .newReleases: NewReleasesSheet()
            case .blindTest: BlindTestSheet()
            case .wrapped: WrappedSheet()
            case .jam: JamSheet()
            case .settings: SettingsSheet()
            case .recognize: AudioRecognitionSheet()
            case .importPlaylist: PlaylistImportSheet()
            }
        }
        .fullScreenCover(isPresented: $showDrivingMode) {
            DrivingModeSheet()
        }
    }
}

public struct ArtworkView: View {
    let urlString: String
    let size: CGFloat
    var cornerRadius: CGFloat = 10
    @EnvironmentObject var vm: MarvinViewModel

    public var body: some View {
        let p = vm.palette
        Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        placeholder(p)
                    }
                }
            } else {
                placeholder(p)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private func placeholder(_ p: MarvinThemePalette) -> some View {
        ZStack {
            p.recessed
            Image(systemName: "music.note")
                .font(.system(size: size * 0.34, weight: .semibold))
                .foregroundStyle(p.textMuted)
        }
    }
}

public struct TrackRowView: View {
    let track: TrackItem
    let context: [TrackItem]
    var onAddToPlaylist: (() -> Void)? = nil
    @EnvironmentObject var vm: MarvinViewModel

    public var body: some View {
        let p = vm.palette
        let isCurrent = vm.currentTrack?.id == track.id
        Button {
            vm.play(track: track, in: context)
        } label: {
            HStack(spacing: 12) {
                ArtworkView(urlString: track.thumbnailUrl, size: 48, cornerRadius: 9)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isCurrent ? p.accent : p.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        if track.explicit {
                            Text("E")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(p.recessed)
                                .foregroundStyle(p.textSecondary)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(p.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Text(track.durationText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(p.textMuted)
                Menu {
                    Button { vm.toggleFavorite(track) } label: {
                        Label(vm.isFavorite(track) ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: vm.isFavorite(track) ? "heart.slash" : "heart")
                    }
                    Button { vm.downloadTrackOffline(track) } label: {
                        Label("Enregistrer hors ligne", systemImage: "arrow.down.circle")
                    }
                    ForEach(vm.playlists.filter { !$0.isFavorites }) { pl in
                        Button { vm.addTrack(track, toPlaylist: pl.id) } label: {
                            Label("Ajouter à \(pl.name)", systemImage: "text.badge.plus")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(p.textSecondary)
                        .frame(width: 28, height: 28)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

public struct MiniPlayerBar: View {
    let track: TrackItem
    let onTap: () -> Void
    @EnvironmentObject var vm: MarvinViewModel

    public var body: some View {
        let p = vm.palette
        HStack(spacing: 10) {
            ArtworkView(urlString: track.thumbnailUrl, size: 42, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(vm.player.liveRadioNowPlaying ?? track.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(p.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            Button { vm.player.togglePlayPause() } label: {
                Image(systemName: vm.player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .foregroundStyle(p.textPrimary)
                    .frame(width: 34, height: 34)
            }
            Button { vm.playNext() } label: {
                Image(systemName: "forward.fill")
                    .font(.subheadline)
                    .foregroundStyle(p.textSecondary)
                    .frame(width: 30, height: 34)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(p.surface.opacity(0.96))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(p.accent.opacity(0.28), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
        .onTapGesture(perform: onTap)
    }
}
