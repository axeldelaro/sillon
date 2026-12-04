# MARVIN v7.0.1 — Android & Windows

Stockage des binaires pré-compilés (**Android `.apk`** et **Windows `.exe`**) via **GitHub Releases** (aucune compilation sur GitHub).

## Téléchargements (`v7.0.1`)

- **Page de téléchargement** : https://axeldelaro.github.io/sillon/
- **Release GitHub `v7.0.1`** : https://github.com/axeldelaro/sillon/releases/tag/v7.0.1

| Plateforme | Fichier | Détails |
| :--- | :--- | :--- |
| **Android (Recommandé)** | `Marvin-arm64.apk` (`64,80 Mo`) | APK allégé `arm64-v8a` (`v7.0.1`) : connexion directe dès l'accueil + sauvegarde portable de compte `.marvin` (Android ↔ Windows, PBKDF2-SHA256 uniquement), isolation stricte invité/profils, **Session Jam** collaborative (QR code + code court, 0 app requise pour les invités), **Normalisation du volume temps réel** (`DynamicsProcessing` MBC + limiteur `-1 dB`, 0 DSP quand OFF), 6 catalogues unifiés, aléatoire équilibré, Mixs automatiques, Sync Wi-Fi et Android Auto. |
| **Android (Universel)** | `Marvin-universal.apk` (`106,28 Mo`) | Version universelle `arm64-v8a` + `armeabi-v7a` pour anciens appareils 32 bits. |
| **Windows (Pack complet)** | `Marvin-Windows-Complet.zip` (`81,99 Mo`) | Pack portable prêt à décompresser (`Marvin.exe v7.0.1` + `tools/ffmpeg.exe` + `tools/yt-dlp.exe`). |
| **Windows (Exécutable seul)** | `Marvin.exe` (`22,89 Mo`) | Logiciel bureau Windows MARVIN (`v7.0.1`) : connexion directe dès l'accueil + transfert portable `.marvin` Android ↔ Windows, **Session Jam** collaborative locale (QR code SVG + code court + votes stables), **Normalisation du volume temps réel** Web Audio (lazy `AudioContext`), 6 catalogues unifiés, aléatoire équilibré, Mixs automatiques, Sync hors-ligne et design OLED 2026. |
