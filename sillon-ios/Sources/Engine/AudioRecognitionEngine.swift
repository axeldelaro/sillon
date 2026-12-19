import AVFoundation
import Foundation
import ShazamKit

public struct RecognizedSong: Equatable {
    public let title: String
    public let artist: String
    public let artworkUrl: String
}

/// Official Apple ShazamKit on-device microphone song recognizer (100% free, native iOS 16+).
@MainActor
public final class AudioRecognitionEngine: NSObject, ObservableObject {
    @Published public var isListening: Bool = false
    @Published public var statusText: String = ""
    @Published public var recognizedSong: RecognizedSong? = nil
    @Published public var matchedTrack: TrackItem? = nil

    private let audioEngine = AVAudioEngine()
    private var shazamSession: SHSession?
    private var timeoutTask: Task<Void, Never>?

    public func startListening(onBeforeStart: (() -> Void)? = nil) {
        stopListening()
        onBeforeStart?()
        recognizedSong = nil
        matchedTrack = nil
        statusText = "Autorisation micro…"

        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                guard granted else {
                    self.statusText = "Autorisez le micro dans Réglages pour identifier une musique."
                    return
                }
                self.beginCapture()
            }
        }
    }

    private func beginCapture() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try audioSession.setActive(true)

            let session = SHSession()
            session.delegate = self
            self.shazamSession = session

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak session] buffer, time in
                session?.matchStreamingBuffer(buffer, at: time)
            }
            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            statusText = "Écoute en cours… Rapprochez le téléphone de la musique"

            timeoutTask = Task {
                try? await Task.sleep(nanoseconds: 14_000_000_000)
                if !Task.isCancelled && self.isListening {
                    self.stopListening()
                    self.statusText = "Aucun titre reconnu. Réessayez dans un endroit plus calme."
                }
            }
        } catch {
            statusText = "Impossible de démarrer l'écoute micro."
            stopListening()
        }
    }

    public func stopListening() {
        timeoutTask?.cancel()
        timeoutTask = nil
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        shazamSession = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
    }
}

extension AudioRecognitionEngine: SHSessionDelegate {
    nonisolated public func session(_ session: SHSession, didFind match: SHMatch) {
        let first = match.mediaItems.first
        let title = first?.title ?? ""
        let artist = first?.artist ?? ""
        let art = first?.artworkURL?.absoluteString ?? ""
        Task { @MainActor in
            guard self.isListening, !title.isEmpty else { return }
            self.stopListening()
            self.recognizedSong = RecognizedSong(title: title, artist: artist, artworkUrl: art)
            self.statusText = "Titre identifié !"
            let searchRes = await CatalogEngine.shared.searchUnified(query: "\(artist) \(title)", hideExplicit: false)
            self.matchedTrack = searchRes.tracks.first
        }
    }

    nonisolated public func session(_ session: SHSession, didNotFindMatchFor signature: SHSignature, error: Error?) {
        Task { @MainActor in
            if self.isListening {
                self.statusText = "Analyse audio en cours…"
            }
        }
    }
}
