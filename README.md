# Sillon v3.2.0 — Studio Musical Autonome (Android & Windows)

Stockage des binaires pré-compilés (**Android `.apk`** et **Windows `.exe`**) via **GitHub Releases** (aucune compilation sur GitHub, système Web retiré).

## Téléchargements (`v3.2.0`)

- **Page de téléchargement rapide** : https://axeldelaro.github.io/sillon/
- **Release GitHub `v3.2.0`** : https://github.com/axeldelaro/sillon/releases/tag/v3.2.0

| Plateforme | Fichier | Détails |
| :--- | :--- | :--- |
| **Android (Recommandé)** | `Sillon-arm64.apk` (`63,65 Mo`) | APK allégé `arm64-v8a` (`v3.2.0`) : proxy local `Range` 1,5 Mo + cache audio disque LRU 150 Mo (piste suivante `< 30 ms`, sauvegarde hors ligne `< 1 s`), UI 60/120 FPS (zéro recomposition 5×/s), reprise exacte de session (app & Bluetooth Peugeot Partner), Android Auto, worker `yt-dlp 2026.11.23` double voie chaud, recherche HTTP InnerTube + Deezer + SoundCloud, Mode Flow, Lire ensuite / file réorganisable, vitesse & crossfade, reprise réseau auto et synchro `.sillon`. |
| **Android (Universel)** | `Sillon-universal.apk` (`105,14 Mo`) | Version universelle `arm64-v8a` + `armeabi-v7a` pour anciens appareils 32 bits. |
| **Windows (Pack complet)** | `Sillon-Windows-Complet.zip` (`81,38 Mo`) | Pack portable prêt à décompresser (`Sillon.exe v3.2.0` + `tools/ffmpeg.exe` + `tools/yt-dlp.exe`). |
| **Windows (Exécutable seul)** | `Sillon.exe` (`22,28 Mo`) | Logiciel bureau autonome : cache audio disque LRU 250 Mo + proxy Range 1,5 Mo, `navigator.mediaSession` Windows & raccourcis clavier, reprise de session, cache de correspondances 7 jours, Mode Flow préchargé, Lire ensuite / file réorganisable, vitesse & crossfade, égaliseur 5 bandes, paroles `.lrc` hors ligne, éditeur de tags/pochettes et synchro `.sillon`. |
