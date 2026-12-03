# Sillon v3.3.0 — Studio Musical Autonome (Android & Windows)

Stockage des binaires pré-compilés (**Android `.apk`** et **Windows `.exe`**) via **GitHub Releases** (aucune compilation sur GitHub, système Web retiré).

## Téléchargements (`v3.3.0`)

- **Page de téléchargement rapide** : https://axeldelaro.github.io/sillon/
- **Release GitHub `v3.3.0`** : https://github.com/axeldelaro/sillon/releases/tag/v3.3.0

| Plateforme | Fichier | Détails |
| :--- | :--- | :--- |
| **Android (Recommandé)** | `Sillon-arm64.apk` (`63,69 Mo`) | APK allégé `arm64-v8a` (`v3.3.0`) : résolution audio HTTP directe en `0,17 s` (zéro Python/QuickJS sur le chemin rapide), 3 téléchargements parallèles + blocs Range 1,5 Mo + cache audio LRU 150 Mo, onglet **Bibliothèque** garanti permanent sur Peugeot Partner / Android Auto (miroir disque + icônes vectorielles + `EXTRA_RECENT` + `onSearch`), Accueil vivant façon Deezer/Spotify, Mode Flow, SoundCloud + Deezer + YouTube, UI 120 FPS, vitesse/crossfade, égaliseur 5 bandes, paroles `.lrc` hors ligne et synchro `.sillon`. |
| **Android (Universel)** | `Sillon-universal.apk` (`105,18 Mo`) | Version universelle `arm64-v8a` + `armeabi-v7a` pour anciens appareils 32 bits. |
| **Windows (Pack complet)** | `Sillon-Windows-Complet.zip` (`81,40 Mo`) | Pack portable prêt à décompresser (`Sillon.exe v3.3.0` + `tools/ffmpeg.exe` + `tools/yt-dlp.exe`). |
| **Windows (Exécutable seul)** | `Sillon.exe` (`22,29 Mo`) | Logiciel bureau autonome : résolution audio HTTP directe en `0,15 s`, 4 téléchargements parallèles, Accueil Studio vivant (Flow, Écoutés récemment, Artistes favoris), cache audio LRU 250 Mo + proxy Range 1,5 Mo, `navigator.mediaSession` Windows & raccourcis clavier, égaliseur 5 bandes, paroles `.lrc` hors ligne, éditeur de tags/pochettes et synchro `.sillon`. |
