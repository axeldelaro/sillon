import SwiftUI

public struct NowPlayingSheet: View {
    @EnvironmentObject var vm: MarvinViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var activeTab: Int = 0 // 0=Player, 1=Lyrics, 2=Queue, 3=Audio & EQ

    public var body: some View {
        let p = vm.palette
        ZStack {
            LinearGradient(colors: [p.topGlow, p.canvas], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            if activeTab == 0, vm.settings.canvasVideoEnabled, let cUrl = vm.canvasVideoUrl {
                CanvasVideoPlayerView(url: cUrl)
                    .ignoresSafeArea()
                    .opacity(0.65)
                LinearGradient(
                    colors: [.black.opacity(0.45), .black.opacity(0.25), .black.opacity(0.88)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }

            VStack(spacing: 14) {
                Capsule()
                    .fill(p.textMuted.opacity(0.45))
                    .frame(width: 40, height: 5)
                    .padding(.top, 10)

                Picker("", selection: $activeTab) {
                    Text(vm.isEnglish ? "Player" : "Lecteur").tag(0)
                    Text(vm.isEnglish ? "Lyrics" : "Paroles").tag(1)
                    Text(vm.isEnglish ? "Queue" : "File").tag(2)
                    Text("Audio & EQ").tag(3)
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
        }
    }

    @ViewBuilder
    private func playerPane(_ p: MarvinThemePalette) -> some View {
        if let track = vm.currentTrack {
            let hasCanvas = vm.settings.canvasVideoEnabled && vm.canvasVideoUrl != nil
            VStack(spacing: 18) {
                if hasCanvas {
                    Spacer(minLength: 90)
                } else {
                    ArtworkView(urlString: track.thumbnailUrl, size: 270, cornerRadius: 20)
                        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
                        .padding(.top, 8)
                }

                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(vm.player.liveRadioNowPlaying ?? track.title)
                            .font(.title3.bold())
                            .foregroundStyle(hasCanvas ? .white : p.textPrimary)
                            .lineLimit(2)
                        Text(track.artist)
                            .font(.subheadline)
                            .foregroundStyle(hasCanvas ? Color.white.opacity(0.78) : p.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if !track.isLiveRadio {
                        Button {
                            vm.updateSettings { $0.canvasVideoEnabled.toggle() }
                        } label: {
                            Image(systemName: vm.settings.canvasVideoEnabled ? "film.fill" : "film")
                                .font(.title3)
                                .foregroundStyle(vm.settings.canvasVideoEnabled ? p.accent : p.textSecondary)
                        }
                        Button { vm.toggleFavorite(track) } label: {
                            Image(systemName: vm.isFavorite(track) ? "heart.fill" : "heart")
                                .font(.title2)
                                .foregroundStyle(vm.isFavorite(track) ? p.accent : (hasCanvas ? .white : p.textSecondary))
                        }
                        Button { vm.downloadTrackOffline(track) } label: {
                            Image(systemName: SmartOfflineCache.shared.isCached(track) ? "checkmark.circle.fill" : "arrow.down.circle")
                                .font(.title2)
                                .foregroundStyle(SmartOfflineCache.shared.isCached(track) ? p.success : (hasCanvas ? .white : p.textSecondary))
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
                            Text(formatSec(vm.player.currentTimeSec)).font(.caption2.monospacedDigit()).foregroundStyle(hasCanvas ? .white.opacity(0.8) : p.textMuted)
                            Spacer()
                            Text(formatSec(vm.player.durationSec)).font(.caption2.monospacedDigit()).foregroundStyle(hasCanvas ? .white.opacity(0.8) : p.textMuted)
                        }
                    }
                    .padding(.horizontal, 22)
                }

                // Transport Controls
                HStack(spacing: 28) {
                    Button { vm.toggleShuffle() } label: {
                        Image(systemName: "shuffle")
                            .font(.title3)
                            .foregroundStyle(vm.shuffleEnabled ? p.accent : (hasCanvas ? .white.opacity(0.85) : p.textSecondary))
                    }
                    Button { vm.playPrevious() } label: {
                        Image(systemName: "backward.fill").font(.title).foregroundStyle(hasCanvas ? .white : p.textPrimary)
                    }
                    Button { vm.player.togglePlayPause() } label: {
                        Image(systemName: vm.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title)
                            .foregroundStyle(hasCanvas ? Color.black : (p.isDark ? Color.black : Color.white))
                            .frame(width: 66, height: 66)
                            .background(hasCanvas ? Color.white : p.textPrimary)
                            .clipShape(Circle())
                    }
                    Button { vm.playNext() } label: {
                        Image(systemName: "forward.fill").font(.title).foregroundStyle(hasCanvas ? .white : p.textPrimary)
                    }
                    Button { vm.cycleRepeat() } label: {
                        Image(systemName: vm.repeatMode == 2 ? "repeat.1" : "repeat")
                            .font(.title3)
                            .foregroundStyle(vm.repeatMode > 0 ? p.accent : (hasCanvas ? .white.opacity(0.85) : p.textSecondary))
                    }
                }
                .padding(.bottom, 12)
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
        let prof = vm.player.activeAudioProfile
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Active Audio Output Profile Header
                HStack {
                    Label(vm.player.activeRouteName, systemImage: "headphones")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(p.accent)
                    Spacer()
                    Toggle("Égaliseur 10 bandes", isOn: Binding(
                        get: { prof.eqEnabled },
                        set: { val in vm.updateActiveAudioProfile { $0.eqEnabled = val } }
                    ))
                    .labelsHidden()
                    .tint(p.accent)
                }
                .padding(12)
                .background(p.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                // 9 Studio EQ Presets
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(EqPreset.allCases) { preset in
                            let active = prof.preset == preset
                            Button {
                                vm.updateActiveAudioProfile {
                                    $0.eqEnabled = preset != .flat
                                    $0.preset = preset
                                    if preset != .custom {
                                        $0.bandsDb = preset.bandsDb
                                        $0.bassBoost = preset.defaultBassBoost
                                    }
                                }
                            } label: {
                                Text(preset.label(en: vm.isEnglish))
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 11).padding(.vertical, 7)
                                    .background(active ? p.accent : p.surface)
                                    .foregroundStyle(active ? .black : p.textPrimary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }

                // 10-Band Frequency Sliders (31 Hz .. 16 kHz)
                VStack(spacing: 6) {
                    ForEach(0..<10, id: \.self) { idx in
                        HStack(spacing: 10) {
                            Text(EqPreset.freqLabels[idx])
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(p.textSecondary)
                                .frame(width: 30, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { Double(idx < prof.bandsDb.count ? prof.bandsDb[idx] : 0) },
                                    set: { val in
                                        vm.updateActiveAudioProfile {
                                            $0.eqEnabled = true
                                            $0.preset = .custom
                                            if $0.bandsDb.count < 10 { $0.bandsDb = EqPreset.flat.bandsDb }
                                            $0.bandsDb[idx] = Float(val)
                                        }
                                    }
                                ),
                                in: -12...12,
                                step: 0.5
                            )
                            .tint(p.accent)
                            Text(String(format: "%+.0f dB", idx < prof.bandsDb.count ? prof.bandsDb[idx] : 0))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(p.textMuted)
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                }
                .padding(12)
                .background(p.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                // Bass Boost & Volume Normalization
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Renforcement des basses").font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary)
                        Spacer()
                        Text("\(Int(prof.bassBoost * 100)) %").font(.caption.monospacedDigit()).foregroundStyle(p.accent)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(prof.bassBoost) },
                            set: { val in vm.updateActiveAudioProfile { $0.eqEnabled = true; $0.bassBoost = Float(val) } }
                        ),
                        in: 0...1
                    ).tint(p.accent)

                    Toggle(isOn: Binding(
                        get: { prof.normalizeVolume },
                        set: { val in vm.updateActiveAudioProfile { $0.normalizeVolume = val } }
                    )) {
                        VStack(alignment: .leading) {
                            Text("Normalisation du volume").font(.subheadline.weight(.semibold)).foregroundStyle(p.textPrimary)
                            Text("Niveau homogène entre tous les titres").font(.caption).foregroundStyle(p.textSecondary)
                        }
                    }.tint(p.accent)
                }
                .padding(12)
                .background(p.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))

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
