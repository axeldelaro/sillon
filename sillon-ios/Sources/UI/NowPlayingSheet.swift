import SwiftUI

public struct NowPlayingSheet: View {
    @EnvironmentObject var vm: MarvinViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var activeTab: Int = 0 // 0=Player, 1=Lyrics, 2=Queue, 3=Audio

    public var body: some View {
        let p = vm.palette
        VStack(spacing: 16) {
            Capsule()
                .fill(p.textMuted.opacity(0.4))
                .frame(width: 40, height: 5)
                .padding(.top, 10)

            Picker("", selection: $activeTab) {
                Text(vm.isEnglish ? "Player" : "Lecteur").tag(0)
                Text(vm.isEnglish ? "Lyrics" : "Paroles").tag(1)
                Text(vm.isEnglish ? "Queue" : "File").tag(2)
                Text("Audio").tag(3)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)

            if activeTab == 0 {
                playerPane(p)
            } else if activeTab == 1 {
                lyricsPane(p)
            } else if activeTab == 2 {
                queuePane(p)
            } else {
                audioControlsPane(p)
            }
            Spacer(minLength: 0)
        }
        .background(
            LinearGradient(colors: [p.topGlow, p.canvas], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }

    @ViewBuilder
    private func playerPane(_ p: MarvinThemePalette) -> some View {
        if let track = vm.currentTrack {
            VStack(spacing: 18) {
                ArtworkView(urlString: track.thumbnailUrl, size: 280, cornerRadius: 20)
                    .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
                    .padding(.top, 8)

                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(vm.player.liveRadioNowPlaying ?? track.title)
                            .font(.title3.bold())
                            .foregroundStyle(p.textPrimary)
                            .lineLimit(2)
                        Text(track.artist)
                            .font(.subheadline)
                            .foregroundStyle(p.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if !track.isLiveRadio {
                        Button { vm.toggleFavorite(track) } label: {
                            Image(systemName: vm.isFavorite(track) ? "heart.fill" : "heart")
                                .font(.title2)
                                .foregroundStyle(vm.isFavorite(track) ? p.accent : p.textSecondary)
                        }
                        Button { vm.downloadTrackOffline(track) } label: {
                            Image(systemName: SmartOfflineCache.shared.isCached(track) ? "checkmark.circle.fill" : "arrow.down.circle")
                                .font(.title2)
                                .foregroundStyle(SmartOfflineCache.shared.isCached(track) ? p.success : p.textSecondary)
                        }
                    }
                }
                .padding(.horizontal, 22)

                if track.isLiveRadio {
                    HStack(spacing: 8) {
                        Circle().fill(p.error).frame(width: 8, height: 8)
                        Text("DIRECT EN COURS").font(.caption.weight(.heavy)).foregroundStyle(p.error)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(p.error.opacity(0.16)).clipShape(Capsule())
                } else {
                    VStack(spacing: 6) {
                        Slider(
                            value: Binding(
                                get: { vm.player.currentTimeSec },
                                set: { vm.player.seek(to: $0) }
                            ),
                            in: 0...max(1, vm.player.durationSec)
                        )
                        .tint(p.accent)
                        HStack {
                            Text(formatSec(vm.player.currentTimeSec)).font(.caption2.monospacedDigit()).foregroundStyle(p.textMuted)
                            Spacer()
                            Text(formatSec(vm.player.durationSec)).font(.caption2.monospacedDigit()).foregroundStyle(p.textMuted)
                        }
                    }
                    .padding(.horizontal, 22)
                }

                // Transport Controls
                HStack(spacing: 28) {
                    Button { vm.toggleShuffle() } label: {
                        Image(systemName: "shuffle")
                            .font(.title3)
                            .foregroundStyle(vm.shuffleEnabled ? p.accent : p.textSecondary)
                    }
                    Button { vm.playPrevious() } label: {
                        Image(systemName: "backward.fill").font(.title).foregroundStyle(p.textPrimary)
                    }
                    Button { vm.player.togglePlayPause() } label: {
                        Image(systemName: vm.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title)
                            .foregroundStyle(p.isDark ? Color.black : Color.white)
                            .frame(width: 66, height: 66)
                            .background(p.textPrimary)
                            .clipShape(Circle())
                    }
                    Button { vm.playNext() } label: {
                        Image(systemName: "forward.fill").font(.title).foregroundStyle(p.textPrimary)
                    }
                    Button { vm.cycleRepeat() } label: {
                        Image(systemName: vm.repeatMode == 2 ? "repeat.1" : "repeat")
                            .font(.title3)
                            .foregroundStyle(vm.repeatMode > 0 ? p.accent : p.textSecondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func lyricsPane(_ p: MarvinThemePalette) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !vm.syncedLyrics.isEmpty {
                    let curMs = Int(vm.player.currentTimeSec * 1000)
                    let activeIdx = vm.syncedLyrics.lastIndex(where: { $0.timeMs <= curMs }) ?? -1
                    ForEach(Array(vm.syncedLyrics.enumerated()), id: \.element.id) { idx, line in
                        Text(line.text)
                            .font(idx == activeIdx ? .title3.bold() : .body)
                            .foregroundStyle(idx == activeIdx ? p.accent : p.textSecondary)
                            .onTapGesture { vm.player.seek(to: Double(line.timeMs) / 1000.0) }
                    }
                } else if !vm.plainLyrics.isEmpty {
                    Text(vm.plainLyrics).font(.body).foregroundStyle(p.textPrimary)
                } else {
                    Text(vm.isEnglish ? "No lyrics available for this track." : "Aucune parole disponible pour ce titre.")
                        .foregroundStyle(p.textMuted)
                        .padding(.top, 40)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(20)
        }
    }

    @ViewBuilder
    private func queuePane(_ p: MarvinThemePalette) -> some View {
        List {
            ForEach(Array(vm.queue.enumerated()), id: \.offset) { idx, tr in
                Button {
                    vm.play(track: tr, in: vm.queue)
                } label: {
                    HStack(spacing: 10) {
                        ArtworkView(urlString: tr.thumbnailUrl, size: 42, cornerRadius: 8)
                        VStack(alignment: .leading) {
                            Text(tr.title).font(.subheadline.weight(.semibold))
                                .foregroundStyle(idx == vm.queueIndex ? p.accent : p.textPrimary).lineLimit(1)
                            Text(tr.artist).font(.caption).foregroundStyle(p.textSecondary).lineLimit(1)
                        }
                    }
                }
                .listRowBackground(p.surface)
            }
        }
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func audioControlsPane(_ p: MarvinThemePalette) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Playback Speed (0.75x - 2.0x)
                VStack(alignment: .leading, spacing: 8) {
                    Text(vm.isEnglish ? "Playback speed" : "Vitesse de lecture").font(.headline).foregroundStyle(p.textPrimary)
                    HStack(spacing: 6) {
                        ForEach([0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { spd in
                            let active = abs(vm.settings.playbackSpeed - spd) < 0.01
                            Button {
                                vm.updateSettings { $0.playbackSpeed = spd }
                            } label: {
                                Text("\(spd, specifier: "%.2g")×")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 10).padding(.vertical, 8)
                                    .background(active ? p.accent : p.surface)
                                    .foregroundStyle(active ? .black : p.textPrimary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }

                // Crossfade (0 - 8 s)
                VStack(alignment: .leading, spacing: 8) {
                    Text(vm.isEnglish ? "Crossfade" : "Fondu enchaîné").font(.headline).foregroundStyle(p.textPrimary)
                    HStack(spacing: 8) {
                        ForEach([0, 2, 4, 6, 8], id: \.self) { sec in
                            let active = vm.settings.crossfadeSec == sec
                            Button {
                                vm.updateSettings { $0.crossfadeSec = sec }
                            } label: {
                                Text(sec == 0 ? "Off" : "\(sec) s")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(active ? p.accent : p.surface)
                                    .foregroundStyle(active ? .black : p.textPrimary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }

                Toggle(isOn: Binding(
                    get: { vm.settings.autoMixEnabled },
                    set: { val in vm.updateSettings { $0.autoMixEnabled = val } }
                )) {
                    VStack(alignment: .leading) {
                        Text("AutoMix (BPM)").font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary)
                        Text("Enchaînement intelligent calé sur le tempo").font(.caption).foregroundStyle(p.textSecondary)
                    }
                }
                .tint(p.accent)

                Toggle(isOn: Binding(
                    get: { vm.settings.podcastSkipSilence },
                    set: { val in vm.updateSettings { $0.podcastSkipSilence = val } }
                )) {
                    VStack(alignment: .leading) {
                        Text("Couper les silences (Podcasts)").font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary)
                        Text("Accélère automatiquement les pauses parlées").font(.caption).foregroundStyle(p.textSecondary)
                    }
                }
                .tint(p.accent)

                // Sleep Timer
                VStack(alignment: .leading, spacing: 8) {
                    Text("Minuterie").font(.headline).foregroundStyle(p.textPrimary)
                    HStack(spacing: 8) {
                        ForEach([0, 15, 30, 45, 60], id: \.self) { m in
                            Button {
                                vm.player.setSleepTimer(minutes: m == 0 ? nil : m, endOfTrack: false)
                                vm.showToast(m == 0 ? "Minuterie désactivée" : "Arrêt dans \(m) min")
                            } label: {
                                Text(m == 0 ? "Off" : "\(m) m")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(p.surface).foregroundStyle(p.textPrimary).clipShape(Capsule())
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func formatSec(_ s: Double) -> String {
        let total = max(0, Int(s))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
