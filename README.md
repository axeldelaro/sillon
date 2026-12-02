# Sillon — Studio Musical, Playlists & Téléchargement Audio (`yt-dlp` intégré)

Stockage des binaires pré-compilés (**Windows `.exe`** et **Android `.apk`**) via **GitHub Releases** et page Web hébergée sur **GitHub Pages** (zéro workflow de compilation sur GitHub).

## Accès rapide

- **Page Web (GitHub Pages)** : https://axeldelaro.github.io/sillon/
- **Binaires pré-compilés (Release `v2.0.0`)** : https://github.com/axeldelaro/sillon/releases/tag/v2.0.0

## Les 3 plateformes indépendantes

| Plateforme | Fichier (Release `v2.0.0`) | Autonomie |
| :--- | :--- | :--- |
| **Android** | `Sillon.apk` (`v2.0.1`, `104,83 Mo`) | **100 % autonome** : `yt-dlp 2026.11.23` + Python 3.12 + `FFmpeg` embarqués nativement dans l'APK (`arm64-v8a` / `armeabi-v7a`, correctif HTTP 403 inclus). Téléchargement MP3/M4A/FLAC/OPUS directement sur le téléphone, zéro PC requis. |
| **Windows** | `Sillon.exe` (`22,13 Mo`) / `Sillon-Windows-Complet.zip` (`111,67 Mo`) | **100 % autonome** : `yt-dlp` + `FFmpeg` intégrés, scan du disque, playlists Spotify/Deezer, pochettes carrées et tags ID3v2.3. |
| **Web** | `https://axeldelaro.github.io/sillon/` + `SillonWeb.exe` (`30,73 Mo`) | La page statique GitHub Pages gère en autonomie la recherche d'artistes, discographies, suggestions infinies, playlists locales `.m3u8`, aperçus 30 s et paroles synchronisées LRCLIB. Pour exécuter `yt-dlp` côté serveur web sans PC, déployez le `Dockerfile` fourni sur Render / Hugging Face Spaces / Railway (ou lancez `SillonWeb.exe`). |
