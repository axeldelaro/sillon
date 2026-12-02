/* Sillon GitHub Pages — 100% Static Standalone Web App (Deezer JSONP + LRCLIB + LocalStorage Playlists + GitHub Releases + Optional SillonWeb Local Bridge) */

const RELEASE_BASE = "https://github.com/axeldelaro/sillon/releases/download/v2.0.0";
const RELEASES_PAGE = "https://github.com/axeldelaro/sillon/releases/tag/v2.0.0";

const RELEASE_FILES = [
  {
    id: "apk",
    badge: "Android 8–15 · v2.0.1 (100 % autonome)",
    featured: true,
    title: "Sillon.apk",
    size: "104,83 Mo",
    desc: "Application Android 100 % indépendante avec yt-dlp 2026.11.23 + Python 3.12 + FFmpeg embarqués directement sur le téléphone (aucun PC requis, correctif HTTP 403 inclus) : téléchargement MP3/M4A/FLAC/OPUS, pochettes, tags, playlists Spotify/Deezer/YouTube, suggestions infinies et paroles LRCLIB.",
    url: `${RELEASE_BASE}/Sillon.apk`,
    cta: "Télécharger Sillon.apk v2.0.1",
  },
  {
    id: "win-zip",
    badge: "Windows · Pack autonome complet",
    featured: true,
    title: "Sillon-Windows-Complet.zip",
    size: "111,67 Mo",
    desc: "Pack portable Windows prêt à décompresser : contient Sillon.exe, SillonWeb.exe ainsi que FFmpeg et yt-dlp pré-configurés dans le dossier tools/.",
    url: `${RELEASE_BASE}/Sillon-Windows-Complet.zip`,
    cta: "Télécharger le pack Windows",
  },
  {
    id: "win-exe",
    badge: "Windows 10/11 · Autonome",
    featured: false,
    title: "Sillon.exe",
    size: "22,13 Mo",
    desc: "Logiciel bureau autonome avec yt-dlp intégré, téléchargement MP3/M4A/FLAC/OPUS, pochettes carrées, tags ID3v2.3 et scan automatique de votre dossier Musique.",
    url: `${RELEASE_BASE}/Sillon.exe`,
    cta: "Télécharger Sillon.exe",
  },
  {
    id: "web-exe",
    badge: "Web · Serveur autonome",
    featured: false,
    title: "SillonWeb.exe",
    size: "30,73 Mo",
    desc: "Application Web complète avec yt-dlp intégré (à lancer localement ou via l'image Docker fournie sur Render / Hugging Face Spaces pour un hébergement 24/7 indépendant).",
    url: `${RELEASE_BASE}/SillonWeb.exe`,
    cta: "Télécharger SillonWeb.exe",
  },
];

const GENRES = [
  { id: "for_you", label: "Pour vous" },
  { id: "genre:0", label: "Tendances" },
  { id: "genre:116", label: "Rap / Hip-Hop" },
  { id: "genre:106", label: "Électro" },
  { id: "genre:132", label: "Pop" },
  { id: "genre:152", label: "Rock" },
  { id: "genre:165", label: "R&B" },
  { id: "genre:85", label: "Alternatif" },
  { id: "genre:113", label: "Dance" },
  { id: "genre:129", label: "Jazz" },
];

const STORAGE_KEYS = {
  playlists: "sillon_pages_playlists_v1",
  recents: "sillon_pages_recents_v1",
  theme: "sillon_pages_theme_v1",
  serverUrl: "sillon_pages_server_url_v1",
};

const state = {
  nav: "explore", // explore | discover | playlists | apps
  theme: localStorage.getItem(STORAGE_KEYS.theme) || "dark",
  serverUrl: localStorage.getItem(STORAGE_KEYS.serverUrl) || "",
  serverConnected: false,
  recents: loadJson(STORAGE_KEYS.recents, []),
  playlists: loadPlaylists(),
  activePlaylistId: null,

  query: "",
  loading: false,
  loadingMore: false,
  error: "",
  tracks: [],
  tracksNextIndex: 0,
  tracksHasMore: false,
  matchedArtist: null,
  artistProfile: null,
  artistSubTab: "top",
  importedPlaylist: null,

  discoverMode: "for_you",
  discoverSeedArtistId: "",
  discoverSeedArtistName: "",
  discoverPage: 0,
  discoverHasMore: true,
  discoverHeadline: "Suggestions pour vous",
  discoverSubtitle: "",
  discoverArtists: [],
  discoverTracks: [],
  discoverRing: [],
  discoverLoaded: false,

  queue: [],
  queueIndex: -1,
  shuffle: false,
  repeat: false,
  lyrics: null,

  acOpen: false,
  acItems: [],
};

const $ = (id) => document.getElementById(id);
const stage = $("stage");
const searchInput = $("searchInput");
const searchForm = $("searchForm");
const searchWrap = $("searchWrap");
const clearSearchBtn = $("clearSearchBtn");
const acPopover = $("autocompletePopover");
const audioEl = $("audioEl");

let infiniteObserver = null;
let acTimer = null;
const jsonpCache = new Map();
let jsonpSeq = 0;

function loadJson(key, fallback) {
  try {
    const raw = localStorage.getItem(key);
    return raw ? JSON.parse(raw) : fallback;
  } catch {
    return fallback;
  }
}

function loadPlaylists() {
  const list = loadJson(STORAGE_KEYS.playlists, []);
  if (!Array.isArray(list) || !list.some((p) => p.id === "favorites")) {
    const seeded = [
      { id: "favorites", name: "Favoris", description: "Vos titres enregistrés", cover: "", builtin: true, tracks: [] },
      ...(Array.isArray(list) ? list : []),
    ];
    localStorage.setItem(STORAGE_KEYS.playlists, JSON.stringify(seeded));
    return seeded;
  }
  return list;
}

function savePlaylists() {
  localStorage.setItem(STORAGE_KEYS.playlists, JSON.stringify(state.playlists));
}

function addRecent(q) {
  const cleaned = q.trim();
  if (!cleaned || cleaned.startsWith("http")) return;
  state.recents = [cleaned, ...state.recents.filter((x) => x.toLowerCase() !== cleaned.toLowerCase())].slice(0, 10);
  localStorage.setItem(STORAGE_KEYS.recents, JSON.stringify(state.recents));
}

function esc(s) {
  return String(s ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function formatDur(sec) {
  if (!Number.isFinite(Number(sec)) || Number(sec) <= 0) return "--:--";
  const s = Math.floor(Number(sec));
  return `${Math.floor(s / 60)}:${(s % 60).toString().padStart(2, "0")}`;
}

function formatFans(n) {
  if (!n || n <= 0) return "";
  if (n >= 1e6) return `${(n / 1e6).toFixed(1)} M fans`;
  if (n >= 1e3) return `${Math.round(n / 1e3)} k fans`;
  return `${n} fans`;
}

function toast(msg, kind = "info") {
  const el = document.createElement("div");
  el.className = `toast ${kind}`;
  el.textContent = msg;
  $("toastStack").appendChild(el);
  setTimeout(() => el.remove(), 3400);
}

/* Deezer JSONP Client — works natively on GitHub Pages HTTPS with zero CORS errors */
function deezerJsonp(path) {
  const now = Date.now();
  const cached = jsonpCache.get(path);
  if (cached && cached.exp > now) return Promise.resolve(cached.data);

  return new Promise((resolve, reject) => {
    const cbName = `__sillonDzCb_${++jsonpSeq}_${Math.floor(Math.random() * 1e5)}`;
    const sep = path.includes("?") ? "&" : "?";
    const url = `https://api.deezer.com${path}${sep}output=jsonp&callback=${cbName}`;
    const script = document.createElement("script");
    const timer = setTimeout(() => {
      cleanup();
      reject(new Error("Délai dépassé lors de l'appel Deezer."));
    }, 12000);

    function cleanup() {
      clearTimeout(timer);
      delete window[cbName];
      script.remove();
    }

    window[cbName] = (data) => {
      cleanup();
      if (data && !data.error) {
        if (jsonpCache.size > 200) jsonpCache.clear();
        jsonpCache.set(path, { exp: Date.now() + 300000, data });
      }
      resolve(data);
    };
    script.onerror = () => {
      cleanup();
      reject(new Error("Impossible de joindre l'API Deezer."));
    };
    script.src = url;
    document.head.appendChild(script);
  });
}

function mapDzTrack(item, fallbackArtist = "", fallbackAlbum = "", fallbackCover = "") {
  if (!item || !item.id || !(item.title || item.title_short)) return null;
  const artist = (item.artist && item.artist.name) || fallbackArtist || "Artiste inconnu";
  const artistId = (item.artist && String(item.artist.id || "")) || "";
  const album = (item.album && item.album.title) || fallbackAlbum || "";
  const cover =
    (item.album && (item.album.cover_big || item.album.cover_medium || item.album.cover)) ||
    fallbackCover ||
    "";
  return {
    id: `dz_${item.id}`,
    title: item.title || item.title_short,
    artist,
    artist_id: artistId,
    album,
    duration: item.duration || 0,
    duration_text: formatDur(item.duration),
    thumbnail: cover,
    preview_url: item.preview || "",
    source: "deezer",
    url: "",
  };
}

function mapDzArtist(a) {
  return {
    id: String(a.id || ""),
    name: a.name || "",
    picture: a.picture_big || a.picture_medium || a.picture || "",
    fans_text: formatFans(a.nb_fan),
    nb_album: a.nb_album || 0,
  };
}

function isFav(id) {
  const fav = state.playlists.find((p) => p.id === "favorites");
  return Boolean(fav && fav.tracks.some((t) => t.id === id));
}

function currentTrack() {
  return state.queueIndex >= 0 && state.queueIndex < state.queue.length ? state.queue[state.queueIndex] : null;
}

function disconnectObserver() {
  if (infiniteObserver) {
    infiniteObserver.disconnect();
    infiniteObserver = null;
  }
}

function attachObserver(cb) {
  disconnectObserver();
  const sentinel = $("infiniteSentinel");
  if (!sentinel) return;
  infiniteObserver = new IntersectionObserver(
    (entries) => {
      if (entries.some((e) => e.isIntersecting) && !state.loading && !state.loadingMore) cb();
    },
    { root: stage, rootMargin: "260px" }
  );
  infiniteObserver.observe(sentinel);
}

/* Chrome Sync */
function syncChrome() {
  document.documentElement.setAttribute("data-theme", state.theme);
  document.querySelectorAll("[data-nav]").forEach((el) => el.classList.toggle("active", el.dataset.nav === state.nav));
  document.querySelectorAll("#themeSegment .seg-btn").forEach((b) => b.classList.toggle("active", b.dataset.theme === state.theme));

  $("serverStatusDot").classList.toggle("online", state.serverConnected);
  $("serverStatusText").textContent = state.serverConnected ? "Serveur PC connecté" : "Mode Web";
  $("bridgeStatusLabel").textContent = state.serverConnected ? `Connecté (${state.serverUrl})` : "Autonome (GitHub Pages)";
  $("serverUrlInput").value = state.serverUrl;

  $("sidePlaylists").innerHTML = state.playlists
    .map(
      (p) => `
      <button class="side-pl-btn ${state.nav === "playlists" && state.activePlaylistId === p.id ? "active" : ""}" data-side-pl="${esc(p.id)}">
        <span class="side-pl-name">${esc(p.name)}</span>
        <span class="side-pl-cnt mono">${p.tracks.length}</span>
      </button>`
    )
    .join("");
  $("sidePlaylists").querySelectorAll("[data-side-pl]").forEach((b) => {
    b.onclick = () => { state.activePlaylistId = b.dataset.sidePl; switchNav("playlists", false); };
  });
}

/* Track Row */
function buildTrackRow(track, idx, plCtx = null) {
  const fav = isFav(track.id);
  const playing = currentTrack() && currentTrack().id === track.id && !audioEl.paused;
  const artistHtml = track.artist_id
    ? `<span class="artist-link" data-open-artist="${esc(track.artist_id)}">${esc(track.artist)}</span>`
    : `<span>${esc(track.artist)}</span>`;

  const plBtns = plCtx
    ? `<button class="icon-btn-subtle" data-pl-up="${plCtx.index}" title="Monter">↑</button>
       <button class="icon-btn-subtle" data-pl-down="${plCtx.index}" title="Descendre">↓</button>
       <button class="icon-btn-subtle" data-pl-rem="${esc(track.id)}" title="Retirer">×</button>`
    : "";

  return `
    <div class="track-row ${playing ? "playing-now" : ""}">
      <div class="thumb-wrap">
        <img src="${esc(track.thumbnail)}" alt="" loading="lazy" />
        <button class="thumb-play ${playing ? "active" : ""}" data-play-idx="${idx}" title="Écouter">
          ${playing ? `<svg width="15" height="15" viewBox="0 0 24 24" fill="currentColor"><path d="M6 5h4v14H6zm8 0h4v14h-4z"/></svg>` : `<svg width="15" height="15" viewBox="0 0 24 24" fill="currentColor"><path d="M8 5v14l11-7z"/></svg>`}
        </button>
      </div>
      <div class="track-main">
        <div class="track-title" title="${esc(track.title)}">${esc(track.title)}</div>
        <div class="track-sub">
          ${artistHtml}<span>·</span><span class="mono">${esc(track.duration_text)}</span>
          ${track.album && track.album !== track.title ? `<span>·</span><span class="muted">${esc(track.album)}</span>` : ""}
        </div>
      </div>
      <div class="track-actions">
        ${plBtns}
        <button class="icon-btn-subtle ${fav ? "fav-on" : ""}" data-fav-id="${esc(track.id)}" title="Favori">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="${fav ? "currentColor" : "none"}" stroke="currentColor" stroke-width="1.9"><path d="M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78l1.06 1.06L12 21.23l7.78-7.78 1.06-1.06a5.5 5.5 0 0 0 0-7.78z"/></svg>
        </button>
        <button class="icon-btn-subtle" data-add-pl="${esc(track.id)}" title="Ajouter à une playlist">+</button>
        <button class="icon-btn-subtle" data-radio-id="${esc(track.id)}" title="Suggestions similaires">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><circle cx="12" cy="12" r="2"/><path d="M16.24 7.76a6 6 0 0 1 0 8.49m-8.48-.01a6 6 0 0 1 0-8.49"/></svg>
        </button>
        <button class="btn-dl" data-dl-id="${esc(track.id)}">${state.serverConnected ? "MP3 PC" : "Télécharger"}</button>
      </div>
    </div>`;
}

function bindTrackRows(container, tracks, playlistId = null) {
  const byId = new Map(tracks.map((t) => [t.id, t]));
  container.querySelectorAll("[data-play-idx]").forEach((b) => { b.onclick = () => playFromList(tracks, Number(b.dataset.playIdx)); });
  container.querySelectorAll("[data-open-artist]").forEach((el) => { el.onclick = () => openArtist(el.dataset.openArtist); });
  container.querySelectorAll("[data-fav-id]").forEach((b) => {
    b.onclick = () => {
      const tr = byId.get(b.dataset.favId);
      if (tr) toggleFavorite(tr);
    };
  });
  container.querySelectorAll("[data-add-pl]").forEach((b) => {
    b.onclick = () => {
      const tr = byId.get(b.dataset.addPl);
      if (tr) openAddToPlaylistModal([tr]);
    };
  });
  container.querySelectorAll("[data-radio-id]").forEach((b) => {
    b.onclick = () => {
      const tr = byId.get(b.dataset.radioId);
      if (tr) openArtistSuggestions(tr.artist_id || "", tr.artist);
    };
  });
  container.querySelectorAll("[data-dl-id]").forEach((b) => {
    b.onclick = () => {
      const tr = byId.get(b.dataset.dlId);
      if (tr) requestDownloadTrack(tr);
    };
  });

  if (playlistId) {
    const pl = state.playlists.find((p) => p.id === playlistId);
    container.querySelectorAll("[data-pl-rem]").forEach((b) => {
      b.onclick = () => {
        if (!pl) return;
        pl.tracks = pl.tracks.filter((t) => t.id !== b.dataset.plRem);
        savePlaylists(); syncChrome(); renderStage();
      };
    });
    container.querySelectorAll("[data-pl-up]").forEach((b) => {
      b.onclick = () => {
        const i = Number(b.dataset.plUp);
        if (!pl || i <= 0) return;
        [pl.tracks[i - 1], pl.tracks[i]] = [pl.tracks[i], pl.tracks[i - 1]];
        savePlaylists(); renderStage();
      };
    });
    container.querySelectorAll("[data-pl-down]").forEach((b) => {
      b.onclick = () => {
        const i = Number(b.dataset.plDown);
        if (!pl || i >= pl.tracks.length - 1) return;
        [pl.tracks[i], pl.tracks[i + 1]] = [pl.tracks[i + 1], pl.tracks[i]];
        savePlaylists(); renderStage();
      };
    });
  }
}

async function requestDownloadTrack(track) {
  if (!state.serverConnected || !state.serverUrl) {
    toast("Pour télécharger en MP3 complet, installez Sillon.exe / Sillon.apk ou connectez SillonWeb.exe dans Réglages.");
    switchNav("apps", false);
    return;
  }
  toast(`Conversion en cours sur votre PC : ${track.title}…`);
  try {
    const res = await fetch(`${state.serverUrl}/api/download-sync`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ track }),
    });
    const data = await res.json();
    if (!data.ok) throw new Error(data.error || "Échec conversion.");
    toast(`Prêt : ${data.filename}`, "success");
    const a = document.createElement("a");
    a.href = `${state.serverUrl}${data.download_url}`;
    a.download = data.filename || `${track.title}.mp3`;
    document.body.appendChild(a);
    a.click();
    a.remove();
  } catch (err) {
    toast(`Erreur serveur PC : ${err.message}`, "error");
  }
}

/* Views */
function renderAppsView() {
  stage.innerHTML = `
    <div style="max-width:960px;margin:0 auto;display:flex;flex-direction:column;gap:20px;">
      <div>
        <div class="kicker">GitHub Releases · v2.0.0</div>
        <div class="empty-headline">3 plateformes indépendantes avec yt-dlp intégré</div>
        <div class="empty-sub">Binaires pré-compilés stockés sur GitHub (aucune compilation sur GitHub). Android (.apk) et Windows (.exe) fonctionnent 100 % seuls avec yt-dlp + FFmpeg embarqués.</div>
      </div>

      <div class="apps-grid">
        ${RELEASE_FILES.map((f) => `
          <div class="app-release-card ${f.featured ? "featured" : ""}">
            <div class="app-release-head">
              <span class="app-release-badge ${f.featured ? "accent" : ""}">${esc(f.badge)}</span>
              <span class="mono app-release-meta">${esc(f.size)}</span>
            </div>
            <div class="app-release-title mono">${esc(f.title)}</div>
            <div class="app-release-desc">${esc(f.desc)}</div>
            <a class="btn-primary full-width" href="${esc(f.url)}">${esc(f.cta)}</a>
          </div>`).join("")}
      </div>

      <div class="engine-card" style="flex-direction:row;align-items:center;justify-content:space-between;flex-wrap:wrap;">
        <div>
          <div style="font-weight:600;font-size:13.5px;">Page complète des Releases GitHub</div>
          <div class="muted" style="font-size:12px;">Tous les binaires signés et archives portables sont accessibles sur GitHub.</div>
        </div>
        <a class="btn-secondary" href="${esc(RELEASES_PAGE)}" target="_blank" rel="noopener">Ouvrir sur GitHub ↗</a>
      </div>
    </div>`;
}

function renderExplore() {
  if (state.importedPlaylist) {
    const pl = state.importedPlaylist;
    const tracks = pl.tracks || [];
    stage.innerHTML = `
      <div class="hero-card">
        ${pl.cover ? `<img class="hero-cover" src="${esc(pl.cover)}" alt="" />` : ""}
        <div class="hero-body">
          <div style="display:flex;align-items:center;gap:8px;margin-bottom:4px;">
            <button class="btn-secondary" id="closeImpBtn" style="height:26px;padding:0 9px;font-size:12px;">← Retour</button>
            <span class="mono muted" style="font-size:12px;">${tracks.length} titres</span>
          </div>
          <div class="hero-title">${esc(pl.title)}</div>
          <div class="hero-sub">${esc(pl.subtitle || "")}</div>
        </div>
        <div class="hero-actions">
          <button class="btn-secondary" id="playImpBtn">Tout écouter</button>
          <button class="btn-primary" id="saveImpBtn">Enregistrer dans Mes Playlists</button>
        </div>
      </div>
      <div class="track-list">${tracks.map((t, i) => buildTrackRow(t, i)).join("")}</div>`;
    $("closeImpBtn").onclick = () => { state.importedPlaylist = null; renderStage(); };
    $("playImpBtn").onclick = () => playFromList(tracks, 0);
    $("saveImpBtn").onclick = () => {
      createPlaylistDirect(pl.title, pl.subtitle || "", tracks, pl.cover || "");
      toast(`Playlist « ${pl.title} » enregistrée.`, "success");
    };
    bindTrackRows(stage, tracks);
    return;
  }

  if (state.artistProfile) {
    const prof = state.artistProfile;
    const art = prof.artist;
    let body = "";
    if (state.artistSubTab === "top") {
      body = `
        <div class="track-list" id="activeTrackList">${prof.tracks.map((t, i) => buildTrackRow(t, i)).join("")}</div>
        ${prof.tracksHasMore ? `<div class="infinite-sentinel" id="infiniteSentinel"><span class="spinner"></span><span>Chargement des titres suivants…</span></div>` : ""}`;
    } else if (state.artistSubTab === "albums") {
      body = `
        <div class="album-grid" id="artistAlbumGrid">
          ${prof.albums.map((a) => `
            <button class="album-card" data-alb-id="${esc(a.id)}">
              <img src="${esc(a.cover)}" alt="" loading="lazy" />
              <div class="album-card-body">
                <div class="album-card-title">${esc(a.title)}</div>
                <div class="muted mono" style="font-size:11.5px;margin-top:3px;">${esc(a.year)}${a.year ? " · " : ""}${esc(a.typeLabel)}</div>
              </div>
            </button>`).join("")}
        </div>
        ${prof.albumsHasMore ? `<div class="infinite-sentinel" id="infiniteSentinel"><span class="spinner"></span><span>Chargement de la discographie…</span></div>` : ""}`;
    } else {
      body = `
        <div class="artist-rail" style="flex-wrap:wrap;overflow:visible;">
          ${prof.related.map((r) => `
            <button class="artist-card" style="width:142px;" data-open-artist="${esc(r.id)}">
              <img src="${esc(r.picture)}" alt="" loading="lazy" />
              <div class="artist-card-name">${esc(r.name)}</div>
              <div class="muted mono" style="font-size:11px;">${esc(r.fans_text)}</div>
            </button>`).join("")}
        </div>`;
    }

    stage.innerHTML = `
      <div class="hero-card">
        <img class="hero-avatar" src="${esc(art.picture)}" alt="" />
        <div class="hero-body">
          <div class="kicker" style="margin-bottom:2px;">Fiche Artiste</div>
          <div class="hero-title">${esc(art.name)}</div>
          <div class="hero-sub mono">${esc(art.fans_text)}${art.nb_album ? ` · ${art.nb_album} sorties` : ""}</div>
        </div>
        <div class="hero-actions">
          <button class="btn-secondary" id="artPlayBtn">Écouter Top</button>
          <button class="btn-primary" id="artRadioBtn">Suggestions similaires</button>
        </div>
      </div>
      <div class="pill-bar">
        <button class="pill-btn ${state.artistSubTab === "top" ? "active" : ""}" data-asub="top">Top titres (${prof.tracksTotal})</button>
        <button class="pill-btn ${state.artistSubTab === "albums" ? "active" : ""}" data-asub="albums">Discographie (${prof.albumsTotal})</button>
        <button class="pill-btn ${state.artistSubTab === "related" ? "active" : ""}" data-asub="related">Artistes similaires</button>
      </div>
      ${body}`;

    $("artPlayBtn").onclick = () => playFromList(prof.tracks, 0);
    $("artRadioBtn").onclick = () => openArtistSuggestions(art.id, art.name);
    stage.querySelectorAll("[data-asub]").forEach((b) => { b.onclick = () => { state.artistSubTab = b.dataset.asub; renderStage(); }; });
    if (state.artistSubTab === "top") {
      bindTrackRows(stage, prof.tracks);
      if (prof.tracksHasMore) attachObserver(loadMoreArtistTracks);
    } else if (state.artistSubTab === "albums") {
      stage.querySelectorAll("[data-alb-id]").forEach((c) => { c.onclick = () => openDeezerAlbum(c.dataset.albId); });
      if (prof.albumsHasMore) attachObserver(loadMoreArtistAlbums);
    } else {
      stage.querySelectorAll("[data-open-artist]").forEach((c) => { c.onclick = () => openArtist(c.dataset.openArtist); });
    }
    return;
  }

  if (!state.query && !state.tracks.length) {
    const chips = state.recents.length ? state.recents : ["Daft Punk", "Stromae", "Damso", "Nujabes", "L'Impératrice"];
    stage.innerHTML = `
      <div class="empty-home">
        <div>
          <div class="empty-headline">Explorez, créez vos playlists et téléchargez Sillon.</div>
          <div class="empty-sub">Recherche d'artistes, discographies officielles, suggestions infinies, paroles synchronisées et accès direct aux applications Windows (.exe) et Android (.apk).</div>
        </div>
        <div>
          <div class="kicker">${state.recents.length ? "Recherches récentes" : "Artistes à explorer"}</div>
          <div class="chips-row">${chips.map((c) => `<button class="chip-btn" data-qa="${esc(c)}">${esc(c)}</button>`).join("")}</div>
        </div>
        <div class="chips-row">
          <button class="btn-primary" id="goAppsHomeBtn">Télécharger Sillon.apk &amp; Sillon.exe</button>
          <button class="btn-secondary" id="goDiscoverHomeBtn">Suggestions par artiste →</button>
          <button class="btn-secondary" id="newPlHomeBtn">+ Nouvelle playlist</button>
        </div>
      </div>`;
    stage.querySelectorAll("[data-qa]").forEach((b) => {
      b.onclick = () => { searchInput.value = b.dataset.qa; clearSearchBtn.classList.remove("hidden"); performSearch(b.dataset.qa); };
    });
    $("goAppsHomeBtn").onclick = () => switchNav("apps", false);
    $("goDiscoverHomeBtn").onclick = () => switchNav("discover", true);
    $("newPlHomeBtn").onclick = () => openCreatePlaylistModal();
    return;
  }

  const matchedHtml = state.matchedArtist
    ? `<div class="hero-card" style="padding:12px 16px;">
         <img class="hero-avatar" style="width:52px;height:52px;" src="${esc(state.matchedArtist.picture)}" alt="" />
         <div class="hero-body">
           <div class="hero-title" style="font-size:17px;">${esc(state.matchedArtist.name)}</div>
           <div class="hero-sub mono">${esc(state.matchedArtist.fans_text)}${state.matchedArtist.nb_album ? ` · ${state.matchedArtist.nb_album} sorties` : ""}</div>
         </div>
         <div class="hero-actions">
           <button class="btn-ghost" id="mRadioBtn">Suggestions similaires</button>
           <button class="btn-secondary" id="mOpenBtn">Fiche &amp; Discographie →</button>
         </div>
       </div>`
    : "";

  stage.innerHTML = `
    ${matchedHtml}
    <div class="section-bar"><span class="section-title">${esc(state.query)}</span></div>
    <div class="track-list" id="activeTrackList">${state.tracks.map((t, i) => buildTrackRow(t, i)).join("")}</div>
    ${state.tracksHasMore ? `<div class="infinite-sentinel" id="infiniteSentinel"><span class="spinner"></span><span>Chargement des résultats suivants…</span></div>` : ""}`;

  if (state.matchedArtist) {
    $("mOpenBtn").onclick = () => openArtist(state.matchedArtist.id);
    $("mRadioBtn").onclick = () => openArtistSuggestions(state.matchedArtist.id, state.matchedArtist.name);
  }
  bindTrackRows(stage, state.tracks);
  if (state.tracksHasMore) attachObserver(loadMoreSearchTracks);
}

function renderDiscover() {
  stage.innerHTML = `
    <form class="artist-seed-box" id="seedForm">
      <span class="kicker" style="margin:0;">Suggestions par artiste</span>
      <input class="artist-seed-input" id="seedInput" placeholder="Entrez un artiste (ex. Damso, Daft Punk, Laylow)…" value="${esc(state.discoverSeedArtistName)}" />
      <button type="submit" class="btn-secondary">Générer le flux</button>
      ${state.discoverSeedArtistName ? `<button type="button" class="btn-ghost" id="resetSeedBtn">Réinitialiser</button>` : ""}
    </form>

    <div class="pill-bar">
      ${GENRES.map((g) => `<button class="pill-btn ${!state.discoverSeedArtistName && state.discoverMode === g.id ? "active" : ""}" data-gm="${esc(g.id)}">${esc(g.label)}</button>`).join("")}
    </div>

    ${
      state.discoverArtists.length
        ? `<div class="kicker">Artistes recommandés</div>
           <div class="artist-rail">
             ${state.discoverArtists.map((a) => `
               <button class="artist-card" data-open-artist="${esc(a.id)}">
                 <img src="${esc(a.picture)}" alt="" loading="lazy" />
                 <div class="artist-card-name">${esc(a.name)}</div>
                 <div class="muted mono" style="font-size:11px;">${esc(a.fans_text)}</div>
               </button>`).join("")}
           </div>`
        : ""
    }

    <div class="section-bar">
      <div>
        <div class="section-title">${esc(state.discoverHeadline)}</div>
        <div class="muted" style="font-size:12.5px;">${esc(state.discoverSubtitle)}</div>
      </div>
      <button class="btn-secondary" id="playDiscBtn">Écouter le flux</button>
    </div>

    <div class="track-list" id="activeTrackList">${state.discoverTracks.map((t, i) => buildTrackRow(t, i)).join("")}</div>
    ${state.discoverHasMore ? `<div class="infinite-sentinel" id="infiniteSentinel"><span class="spinner"></span><span>Chargement de nouvelles suggestions…</span></div>` : ""}`;

  $("seedForm").onsubmit = (e) => {
    e.preventDefault();
    const v = $("seedInput").value.trim();
    if (v) openArtistSuggestions("", v);
  };
  if ($("resetSeedBtn")) $("resetSeedBtn").onclick = () => loadDiscover("for_you", 0, "", "");
  stage.querySelectorAll("[data-gm]").forEach((b) => { b.onclick = () => loadDiscover(b.dataset.gm, 0, "", ""); });
  stage.querySelectorAll("[data-open-artist]").forEach((c) => { c.onclick = () => openArtist(c.dataset.openArtist); });
  $("playDiscBtn").onclick = () => playFromList(state.discoverTracks, 0);
  bindTrackRows(stage, state.discoverTracks);
  if (state.discoverHasMore && state.discoverTracks.length) attachObserver(loadMoreDiscover);
}

function renderPlaylists() {
  if (state.activePlaylistId) {
    const pl = state.playlists.find((p) => p.id === state.activePlaylistId);
    if (!pl) { state.activePlaylistId = null; renderPlaylists(); return; }
    stage.innerHTML = `
      <div class="hero-card">
        ${pl.cover ? `<img class="hero-cover" src="${esc(pl.cover)}" alt="" />` : `<div class="pl-tile-art" style="width:78px;height:78px;font-size:22px;">${esc((pl.name || "P")[0].toUpperCase())}</div>`}
        <div class="hero-body">
          <div style="display:flex;align-items:center;gap:8px;margin-bottom:4px;">
            <button class="btn-secondary" id="backPlBtn" style="height:26px;padding:0 9px;font-size:12px;">← Playlists</button>
            <span class="mono muted" style="font-size:12px;">${pl.tracks.length} titre${pl.tracks.length > 1 ? "s" : ""}</span>
          </div>
          <div class="hero-title">${esc(pl.name)}</div>
          <div class="hero-sub">${esc(pl.description || "Playlist locale navigateur")}</div>
        </div>
        <div class="hero-actions">
          ${pl.tracks.length ? `<button class="btn-primary" id="playPlBtn">Lire</button><button class="btn-secondary" id="exportM3uBtn">Exporter .m3u8</button>` : ""}
          ${!pl.builtin ? `<button class="btn-ghost" id="renPlBtn">Renommer</button><button class="btn-ghost" style="color:var(--danger)" id="delPlBtn">Supprimer</button>` : ""}
        </div>
      </div>
      ${pl.tracks.length ? `<div class="track-list">${pl.tracks.map((t, i) => buildTrackRow(t, i, { index: i })).join("")}</div>` : `<div class="empty-home" style="margin-top:24px;"><div class="empty-headline">Playlist vide</div><div class="empty-sub">Cliquez sur « + » sur n'importe quel titre pour l'ajouter ici.</div></div>`}`;
    $("backPlBtn").onclick = () => { state.activePlaylistId = null; syncChrome(); renderStage(); };
    if ($("playPlBtn")) $("playPlBtn").onclick = () => playFromList(pl.tracks, 0);
    if ($("exportM3uBtn")) $("exportM3uBtn").onclick = () => exportM3u8(pl);
    if ($("renPlBtn")) {
      $("renPlBtn").onclick = () => {
        const n = prompt("Nouveau nom :", pl.name);
        if (n && n.trim()) { pl.name = n.trim(); savePlaylists(); syncChrome(); renderStage(); }
      };
    }
    if ($("delPlBtn")) {
      $("delPlBtn").onclick = () => {
        if (!confirm(`Supprimer « ${pl.name} » ?`)) return;
        state.playlists = state.playlists.filter((x) => x.id !== pl.id);
        state.activePlaylistId = null;
        savePlaylists(); syncChrome(); renderStage();
      };
    }
    bindTrackRows(stage, pl.tracks, pl.id);
    return;
  }

  stage.innerHTML = `
    <div class="section-bar">
      <span class="section-title">Mes Playlists (${state.playlists.length})</span>
      <button class="btn-primary" id="createPlBtn">+ Nouvelle playlist</button>
    </div>
    <div class="pl-cards-grid">
      ${state.playlists.map((p) => `
        <button class="pl-tile" data-open-pl="${esc(p.id)}">
          ${p.cover ? `<img class="pl-tile-art" src="${esc(p.cover)}" alt="" />` : `<div class="pl-tile-art">${esc((p.name || "P")[0].toUpperCase())}</div>`}
          <div style="min-width:0;">
            <div style="font-weight:650;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">${esc(p.name)}</div>
            <div class="muted mono" style="font-size:12px;margin-top:3px;">${p.tracks.length} titre${p.tracks.length > 1 ? "s" : ""}</div>
          </div>
        </button>`).join("")}
    </div>`;
  $("createPlBtn").onclick = () => openCreatePlaylistModal();
  stage.querySelectorAll("[data-open-pl]").forEach((b) => { b.onclick = () => { state.activePlaylistId = b.dataset.openPl; syncChrome(); renderStage(); }; });
}

function renderStage() {
  disconnectObserver();
  syncChrome();
  if (state.loading) {
    stage.innerHTML = `<div class="infinite-sentinel" style="margin-top:60px;"><span class="spinner"></span><span>Chargement…</span></div>`;
    return;
  }
  if (state.error) {
    stage.innerHTML = `<div class="error-card">${esc(state.error)}</div>`;
    return;
  }
  if (state.nav === "apps") renderAppsView();
  else if (state.nav === "discover") renderDiscover();
  else if (state.nav === "playlists") renderPlaylists();
  else renderExplore();
}

function appendTracksDom(list, newTracks, startIdx) {
  const el = $("activeTrackList");
  if (!el || !newTracks.length) return;
  const wrap = document.createElement("div");
  wrap.innerHTML = newTracks.map((t, i) => buildTrackRow(t, startIdx + i)).join("");
  while (wrap.firstElementChild) {
    const node = wrap.firstElementChild;
    el.appendChild(node);
    bindTrackRows(node, list);
  }
}

/* Search, Artist & Deezer URLs */
async function performSearch(raw) {
  const q = raw.trim();
  if (!q) return;
  closeAutocomplete();
  state.query = q;
  state.loading = true;
  state.error = "";
  state.artistProfile = null;
  state.importedPlaylist = null;
  switchNav("explore", false);

  try {
    // 1. Direct Deezer URL (playlist / album / artist / track)
    const dzMatch = q.match(/deezer\.com\/(?:[a-z]{2}\/)?(playlist|album|track|artist)\/(\d+)/i);
    if (dzMatch) {
      const kind = dzMatch[1].toLowerCase();
      const id = dzMatch[2];
      if (kind === "artist") {
        await openArtist(id);
        return;
      }
      if (kind === "album") {
        await openDeezerAlbum(id);
        return;
      }
      if (kind === "playlist") {
        const d = await deezerJsonp(`/playlist/${id}`);
        const tracks = ((d.tracks && d.tracks.data) || []).map((x) => mapDzTrack(x)).filter(Boolean);
        state.importedPlaylist = { title: d.title || "Playlist Deezer", subtitle: `Playlist Deezer`, cover: d.picture_big || d.picture_medium || "", tracks };
        state.loading = false; renderStage(); return;
      }
      if (kind === "track") {
        const d = await deezerJsonp(`/track/${id}`);
        const tr = mapDzTrack(d);
        state.tracks = tr ? [tr] : [];
        state.tracksHasMore = false;
        state.loading = false; renderStage(); return;
      }
    }

    // 2. Spotify link -> use connected local SillonWeb server if available, else explain clearly
    if (/spotify\.com|spotify\.link|spotify:/i.test(q)) {
      if (state.serverConnected && state.serverUrl) {
        const r = await fetch(`${state.serverUrl}/api/search?q=${encodeURIComponent(q)}`);
        const j = await r.json();
        if (j.ok && j.data && j.data.kind === "playlist_detail") {
          state.importedPlaylist = { title: j.data.playlist_title, subtitle: j.data.playlist_subtitle, cover: j.data.playlist_cover, tracks: j.data.tracks || [] };
          state.loading = false; renderStage(); return;
        }
      }
      state.loading = false;
      state.error = "L'import direct de liens Spotify nécessite Sillon.exe, Sillon.apk ou la connexion à SillonWeb.exe dans Réglages (le navigateur bloque l'accès direct à open.spotify.com depuis GitHub Pages). Les liens Deezer et la recherche d'artistes fonctionnent eux directement ici.";
      renderStage();
      return;
    }

    // 3. Standard Artist / Track Catalog Search via Deezer JSONP
    addRecent(q);
    const [artRes, trkRes] = await Promise.all([
      deezerJsonp(`/search/artist?q=${encodeURIComponent(q)}&limit=3`).catch(() => ({ data: [] })),
      deezerJsonp(`/search/track?q=${encodeURIComponent(q)}&index=0&limit=25`),
    ]);

    const a0 = (artRes.data || [])[0];
    state.matchedArtist = a0 && (a0.name.toLowerCase().includes(q.toLowerCase()) || q.toLowerCase().includes(a0.name.toLowerCase())) ? mapDzArtist(a0) : null;
    state.tracks = (trkRes.data || []).map((x) => mapDzTrack(x)).filter(Boolean);
    state.tracksNextIndex = (trkRes.data || []).length;
    state.tracksHasMore = Boolean(trkRes.next) && state.tracksNextIndex < 250;
  } catch (err) {
    state.error = err.message || "Erreur lors de la recherche.";
  } finally {
    state.loading = false;
    renderStage();
  }
}

async function loadMoreSearchTracks() {
  if (state.loadingMore || !state.tracksHasMore) return;
  state.loadingMore = true;
  try {
    const res = await deezerJsonp(`/search/track?q=${encodeURIComponent(state.query)}&index=${state.tracksNextIndex}&limit=25`);
    const seen = new Set(state.tracks.map((t) => t.id));
    const fresh = (res.data || []).map((x) => mapDzTrack(x)).filter((t) => t && !seen.has(t.id));
    const start = state.tracks.length;
    state.tracks.push(...fresh);
    state.tracksNextIndex += (res.data || []).length;
    state.tracksHasMore = Boolean(res.next) && fresh.length > 0 && state.tracksNextIndex < 250;
    appendTracksDom(state.tracks, fresh, start);
    if (!state.tracksHasMore && $("infiniteSentinel")) $("infiniteSentinel").remove();
  } finally {
    state.loadingMore = false;
  }
}

async function openArtist(artistId) {
  closeAutocomplete();
  state.loading = true; state.error = ""; state.importedPlaylist = null; state.artistSubTab = "top";
  switchNav("explore", false);
  try {
    const [meta, top, alb, rel] = await Promise.all([
      deezerJsonp(`/artist/${artistId}`),
      deezerJsonp(`/artist/${artistId}/top?index=0&limit=25`),
      deezerJsonp(`/artist/${artistId}/albums?index=0&limit=24`),
      deezerJsonp(`/artist/${artistId}/related?limit=16`),
    ]);
    const artist = mapDzArtist(meta);
    addRecent(artist.name);
    const albums = (alb.data || []).map((a) => ({
      id: String(a.id),
      title: a.title,
      cover: a.cover_big || a.cover_medium || a.cover || "",
      year: (a.release_date || "").slice(0, 4),
      releaseDate: a.release_date || "",
      typeLabel: { album: "Album", ep: "EP", single: "Single" }[a.record_type] || "Album",
    })).sort((a, b) => b.releaseDate.localeCompare(a.releaseDate));

    state.artistProfile = {
      artist,
      tracks: (top.data || []).map((x) => mapDzTrack(x, artist.name)).filter(Boolean),
      tracksTotal: top.total || (top.data || []).length,
      tracksNextIndex: (top.data || []).length,
      tracksHasMore: Boolean(top.next),
      albums,
      albumsTotal: alb.total || albums.length,
      albumsNextIndex: (alb.data || []).length,
      albumsHasMore: Boolean(alb.next),
      related: (rel.data || []).map(mapDzArtist),
    };
  } catch (err) {
    state.error = err.message;
  } finally {
    state.loading = false; stage.scrollTop = 0; renderStage();
  }
}

async function loadMoreArtistTracks() {
  const p = state.artistProfile;
  if (!p || state.loadingMore || !p.tracksHasMore) return;
  state.loadingMore = true;
  try {
    const res = await deezerJsonp(`/artist/${p.artist.id}/top?index=${p.tracksNextIndex}&limit=25`);
    const seen = new Set(p.tracks.map((t) => t.id));
    const fresh = (res.data || []).map((x) => mapDzTrack(x, p.artist.name)).filter((t) => t && !seen.has(t.id));
    const start = p.tracks.length;
    p.tracks.push(...fresh);
    p.tracksNextIndex += (res.data || []).length;
    p.tracksHasMore = Boolean(res.next) && fresh.length > 0;
    appendTracksDom(p.tracks, fresh, start);
    if (!p.tracksHasMore && $("infiniteSentinel")) $("infiniteSentinel").remove();
  } finally { state.loadingMore = false; }
}

async function loadMoreArtistAlbums() {
  const p = state.artistProfile;
  if (!p || state.loadingMore || !p.albumsHasMore) return;
  state.loadingMore = true;
  try {
    const res = await deezerJsonp(`/artist/${p.artist.id}/albums?index=${p.albumsNextIndex}&limit=24`);
    const seen = new Set(p.albums.map((a) => a.id));
    const fresh = (res.data || []).filter((a) => !seen.has(String(a.id))).map((a) => ({
      id: String(a.id), title: a.title, cover: a.cover_big || a.cover_medium || "", year: (a.release_date || "").slice(0, 4), typeLabel: { album: "Album", ep: "EP", single: "Single" }[a.record_type] || "Album",
    }));
    p.albums.push(...fresh);
    p.albumsNextIndex += (res.data || []).length;
    p.albumsHasMore = Boolean(res.next) && fresh.length > 0;
    const grid = $("artistAlbumGrid");
    if (grid) {
      fresh.forEach((a) => {
        const btn = document.createElement("button");
        btn.className = "album-card";
        btn.innerHTML = `<img src="${esc(a.cover)}" alt="" loading="lazy" /><div class="album-card-body"><div class="album-card-title">${esc(a.title)}</div><div class="muted mono" style="font-size:11.5px;margin-top:3px;">${esc(a.year)}${a.year ? " · " : ""}${esc(a.typeLabel)}</div></div>`;
        btn.onclick = () => openDeezerAlbum(a.id);
        grid.appendChild(btn);
      });
    }
    if (!p.albumsHasMore && $("infiniteSentinel")) $("infiniteSentinel").remove();
  } finally { state.loadingMore = false; }
}

async function openDeezerAlbum(albumId) {
  state.loading = true; state.error = ""; renderStage();
  try {
    const d = await deezerJsonp(`/album/${albumId}`);
    const cover = d.cover_big || d.cover_medium || "";
    const artist = (d.artist && d.artist.name) || "";
    const tracks = ((d.tracks && d.tracks.data) || []).map((x) => mapDzTrack(x, artist, d.title, cover)).filter(Boolean);
    state.importedPlaylist = { title: d.title || "Album", subtitle: `Album · ${artist}`, cover, tracks };
  } catch (err) { state.error = err.message; }
  finally { state.loading = false; stage.scrollTop = 0; renderStage(); }
}

/* Discover & Infinite Per-Artist Suggestions (100% Client-Side JSONP) */
async function loadDiscover(mode = "for_you", page = 0, seedArtistId = "", seedArtistName = "") {
  state.discoverMode = mode;
  state.discoverSeedArtistId = seedArtistId;
  state.discoverSeedArtistName = seedArtistName;
  state.discoverPage = page;
  state.discoverLoaded = true;
  state.error = "";

  if (page === 0) {
    state.loading = true;
    state.discoverTracks = [];
    state.discoverArtists = [];
    state.discoverRing = [];
    renderStage();
  }

  try {
    const seen = new Set(state.discoverTracks.map((t) => t.id));
    const fresh = [];
    const pushTracks = (arr) => {
      (arr || []).forEach((x) => {
        const tr = mapDzTrack(x);
        if (tr && !seen.has(tr.id)) { seen.add(tr.id); fresh.push(tr); }
      });
    };

    if (mode.startsWith("genre:") && !seedArtistId && !seedArtistName) {
      const gid = mode.split(":")[1] || "0";
      const gLabel = (GENRES.find((g) => g.id === mode) || {}).label || "Tendances";
      state.discoverHeadline = gLabel;
      state.discoverSubtitle = "Flux infini basé sur le classement et les artistes proches";
      if (page === 0) {
        const chart = await deezerJsonp(`/chart/${gid}/tracks?limit=40`);
        const raw = chart.data || [];
        const artMap = new Map();
        raw.forEach((x) => { if (x.artist && x.artist.id && !artMap.has(String(x.artist.id))) artMap.set(String(x.artist.id), mapDzArtist(x.artist)); });
        state.discoverArtists = Array.from(artMap.values()).slice(0, 12);
        state.discoverRing = Array.from(artMap.values());
        pushTracks(raw.slice(0, 25));
      } else if (state.discoverRing.length) {
        const a = state.discoverRing[(page * 2) % state.discoverRing.length];
        const b = state.discoverRing[(page * 2 + 1) % state.discoverRing.length];
        const [r1, r2] = await Promise.all([
          deezerJsonp(`/artist/${a.id}/radio?limit=18`).catch(() => ({ data: [] })),
          deezerJsonp(`/artist/${b.id}/top?limit=15`).catch(() => ({ data: [] })),
        ]);
        pushTracks(r1.data); pushTracks(r2.data);
      }
    } else {
      if (page === 0) {
        let primary = [];
        if (seedArtistId) {
          const m = await deezerJsonp(`/artist/${seedArtistId}`);
          if (m.id) primary.push(mapDzArtist(m));
        } else if (seedArtistName) {
          const sr = await deezerJsonp(`/search/artist?q=${encodeURIComponent(seedArtistName)}&limit=1`);
          if ((sr.data || [])[0]) primary.push(mapDzArtist(sr.data[0]));
        } else {
          const names = [...new Set([...state.playlists.flatMap((p) => p.tracks.map((t) => t.artist)), ...state.recents])].filter(Boolean).slice(0, 3);
          const seedList = names.length ? names : ["Daft Punk", "Stromae", "Damso"];
          const found = await Promise.all(seedList.map((n) => deezerJsonp(`/search/artist?q=${encodeURIComponent(n)}&limit=1`).catch(() => ({ data: [] }))));
          found.forEach((r) => { if ((r.data || [])[0]) primary.push(mapDzArtist(r.data[0])); });
        }

        const relLists = await Promise.all(primary.slice(0, 2).map((a) => deezerJsonp(`/artist/${a.id}/related?limit=12`).catch(() => ({ data: [] }))));
        const seenA = new Set(primary.map((a) => a.id));
        const related = [];
        relLists.forEach((rl) => (rl.data || []).forEach((r) => {
          const id = String(r.id);
          if (!seenA.has(id)) { seenA.add(id); related.push(mapDzArtist(r)); }
        }));

        state.discoverArtists = (related.length ? related : primary).slice(0, 14);
        state.discoverRing = [...primary, ...related];
        state.discoverHeadline = seedArtistName || (primary[0] && seedArtistId) ? `Suggestions · ${primary[0]?.name || seedArtistName}` : "Suggestions pour vous";
        state.discoverSubtitle = primary.length ? `Basé sur : ${primary.map((a) => a.name).join(", ")}` : "Flux musical infini";
      }

      if (state.discoverRing.length) {
        const start = (page * 2) % state.discoverRing.length;
        const picks = [state.discoverRing[start], state.discoverRing[(start + 1) % state.discoverRing.length]];
        const ep = page % 2 === 0 ? "radio" : "top";
        const resList = await Promise.all(picks.map((a) => deezerJsonp(`/artist/${a.id}/${ep}?limit=18`).catch(() => ({ data: [] }))));
        resList.forEach((r) => pushTracks(r.data));
      }
    }

    state.discoverHasMore = page < 15 && fresh.length > 0;
    if (page === 0) {
      state.discoverTracks = fresh.slice(0, 26);
    } else {
      const startIdx = state.discoverTracks.length;
      const toAdd = fresh.slice(0, 24);
      state.discoverTracks.push(...toAdd);
      appendTracksDom(state.discoverTracks, toAdd, startIdx);
      if (!state.discoverHasMore && $("infiniteSentinel")) $("infiniteSentinel").remove();
      return;
    }
  } catch (err) {
    state.error = err.message;
  } finally {
    state.loading = false;
    state.loadingMore = false;
    if (page === 0) renderStage();
  }
}

function loadMoreDiscover() {
  if (state.loadingMore || !state.discoverHasMore) return;
  state.loadingMore = true;
  loadDiscover(state.discoverMode, state.discoverPage + 1, state.discoverSeedArtistId, state.discoverSeedArtistName);
}

function openArtistSuggestions(artistId, artistName) {
  switchNav("discover", false);
  loadDiscover("for_you", 0, artistId || "", artistName || "");
}

/* Playlists Helpers */
function toggleFavorite(track) {
  const fav = state.playlists.find((p) => p.id === "favorites");
  if (!fav) return;
  const exists = fav.tracks.some((t) => t.id === track.id);
  if (exists) { fav.tracks = fav.tracks.filter((t) => t.id !== track.id); toast("Retiré des Favoris"); }
  else { fav.tracks.unshift(track); if (!fav.cover) fav.cover = track.thumbnail || ""; toast(`Ajouté aux Favoris : ${track.title}`, "success"); }
  savePlaylists(); syncChrome(); renderStage();
}

function createPlaylistDirect(name, description = "", tracks = [], cover = "") {
  const pl = { id: `pl_${Date.now().toString(36)}`, name, description, cover: cover || (tracks[0] && tracks[0].thumbnail) || "", builtin: false, tracks: tracks.slice() };
  state.playlists.push(pl);
  savePlaylists();
  syncChrome();
  return pl;
}

function exportM3u8(pl) {
  const lines = ["#EXTM3U", `#PLAYLIST:${pl.name}`];
  pl.tracks.forEach((t) => {
    lines.push(`#EXTINF:${Math.round(t.duration || -1)},${t.artist} - ${t.title}`);
    lines.push(`${t.artist} - ${t.title}.mp3`);
  });
  const blob = new Blob([lines.join("\n") + "\n"], { type: "audio/x-mpegurl;charset=utf-8" });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = `${pl.name.replace(/[<>:"/\\|?*]+/g, "_")}.m3u8`;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}

function closePlaylistModal() { $("playlistModalBackdrop").classList.add("hidden"); $("playlistModal").classList.add("hidden"); }
$("closePlaylistModalBtn").onclick = $("playlistModalBackdrop").onclick = closePlaylistModal;

function openCreatePlaylistModal(initialTracks = []) {
  $("playlistModalTitle").textContent = "Nouvelle playlist";
  $("playlistModalBody").innerHTML = `
    <input class="text-input" id="newPlName" placeholder="Nom de la playlist…" />
    <input class="text-input" id="newPlDesc" placeholder="Description (optionnel)…" />
    <div style="display:flex;justify-content:flex-end;gap:8px;margin-top:6px;">
      <button class="btn-ghost" id="cancelPlBtn">Annuler</button>
      <button class="btn-primary" id="okPlBtn">Créer</button>
    </div>`;
  $("playlistModalBackdrop").classList.remove("hidden"); $("playlistModal").classList.remove("hidden");
  $("newPlName").focus();
  $("cancelPlBtn").onclick = closePlaylistModal;
  $("okPlBtn").onclick = () => {
    const name = $("newPlName").value.trim();
    if (!name) return;
    const pl = createPlaylistDirect(name, $("newPlDesc").value.trim(), initialTracks);
    state.activePlaylistId = pl.id;
    closePlaylistModal();
    toast(`Playlist « ${name} » créée.`, "success");
    switchNav("playlists", false);
  };
}

function openAddToPlaylistModal(tracks) {
  $("playlistModalTitle").textContent = `Ajouter « ${tracks[0].title} »`;
  $("playlistModalBody").innerHTML = `
    ${state.playlists.map((p) => `
      <button class="pl-tile" style="padding:10px;" data-pick-pl="${esc(p.id)}">
        <div class="pl-tile-art" style="width:38px;height:38px;">${esc((p.name || "P")[0].toUpperCase())}</div>
        <div style="flex:1;"><div style="font-weight:600;">${esc(p.name)}</div><div class="muted mono" style="font-size:11.5px;">${p.tracks.length} titres</div></div>
        <span class="btn-secondary" style="height:28px;">Ajouter</span>
      </button>`).join("")}
    <button class="btn-primary full-width" id="createFromAddBtn">+ Nouvelle playlist avec ce titre</button>`;
  $("playlistModalBackdrop").classList.remove("hidden"); $("playlistModal").classList.remove("hidden");
  $("playlistModalBody").querySelectorAll("[data-pick-pl]").forEach((b) => {
    b.onclick = () => {
      const pl = state.playlists.find((x) => x.id === b.dataset.pickPl);
      if (pl) {
        const existing = new Set(pl.tracks.map((t) => t.id));
        tracks.forEach((t) => { if (!existing.has(t.id)) pl.tracks.push(t); });
        if (!pl.cover && pl.tracks[0]) pl.cover = pl.tracks[0].thumbnail || "";
        savePlaylists(); syncChrome();
        toast(`Ajouté à « ${pl.name} ».`, "success");
      }
      closePlaylistModal();
    };
  });
  $("createFromAddBtn").onclick = () => openCreatePlaylistModal(tracks);
}

/* Audio Player & Synced LRCLIB Lyrics */
function playFromList(tracks, idx) {
  if (!tracks || !tracks.length) return;
  state.queue = tracks.slice();
  state.queueIndex = Math.max(0, Math.min(idx, state.queue.length - 1));
  startCurrentTrack();
}

function startCurrentTrack() {
  const tr = currentTrack();
  if (!tr) return;
  $("playerBar").classList.remove("hidden");
  $("playerThumb").src = tr.thumbnail || "";
  $("playerTitle").textContent = tr.title;
  $("playerArtist").textContent = tr.artist;
  $("playerDuration").textContent = tr.duration_text || "0:30";
  $("playerFavBtn").classList.toggle("fav-on", isFav(tr.id));

  let src = tr.preview_url || "";
  if (state.serverConnected && state.serverUrl) {
    const qs = new URLSearchParams({ id: tr.id, preview: tr.preview_url || "", artist: tr.artist, title: tr.title });
    src = `${state.serverUrl}/stream/preview?${qs.toString()}`;
  }
  if (!src) { toast("Aucun aperçu audio disponible pour ce titre.", "error"); return; }
  audioEl.src = src;
  audioEl.volume = Number($("playerVolume").value || 0.9);
  audioEl.play().catch(() => toast("Lecture bloquée par le navigateur.", "error"));
  updatePlayIcon();
  if (!$("lyricsDrawer").classList.contains("hidden")) loadLyricsForCurrent();
}

function updatePlayIcon() {
  $("playerPlayIcon").innerHTML = audioEl.paused ? `<path d="M8 5v14l11-7z"/>` : `<path d="M6 5h4v14H6zm8 0h4v14h-4z"/>`;
}

function playNext() {
  if (!state.queue.length) return;
  if (state.repeat) { audioEl.currentTime = 0; audioEl.play(); return; }
  state.queueIndex = state.shuffle && state.queue.length > 1 ? Math.floor(Math.random() * state.queue.length) : (state.queueIndex + 1) % state.queue.length;
  startCurrentTrack();
}

function playPrev() {
  if (!state.queue.length) return;
  if (audioEl.currentTime > 3) { audioEl.currentTime = 0; return; }
  state.queueIndex = (state.queueIndex - 1 + state.queue.length) % state.queue.length;
  startCurrentTrack();
}

$("playerPlayBtn").onclick = () => { if (audioEl.paused) audioEl.play().catch(() => {}); else audioEl.pause(); updatePlayIcon(); };
$("playerNextBtn").onclick = playNext;
$("playerPrevBtn").onclick = playPrev;
$("playerShuffleBtn").onclick = () => { state.shuffle = !state.shuffle; $("playerShuffleBtn").classList.toggle("active-ctrl", state.shuffle); };
$("playerRepeatBtn").onclick = () => { state.repeat = !state.repeat; $("playerRepeatBtn").classList.toggle("active-ctrl", state.repeat); };
$("playerVolume").oninput = () => { audioEl.volume = Number($("playerVolume").value); };
$("playerSeek").oninput = () => { if (Number.isFinite(audioEl.duration) && audioEl.duration > 0) audioEl.currentTime = (Number($("playerSeek").value) / 100) * audioEl.duration; };
$("playerFavBtn").onclick = () => { const tr = currentTrack(); if (tr) toggleFavorite(tr); };

audioEl.addEventListener("play", updatePlayIcon);
audioEl.addEventListener("pause", updatePlayIcon);
audioEl.addEventListener("ended", playNext);
audioEl.addEventListener("timeupdate", () => {
  $("playerCurrent").textContent = formatDur(audioEl.currentTime);
  if (Number.isFinite(audioEl.duration) && audioEl.duration > 0) {
    $("playerDuration").textContent = formatDur(audioEl.duration);
    $("playerSeek").value = (audioEl.currentTime / audioEl.duration) * 100;
  }
  if (state.lyrics && state.lyrics.synced && state.lyrics.synced.length && !$("lyricsDrawer").classList.contains("hidden")) {
    const ms = audioEl.currentTime * 1000;
    let active = -1;
    for (let i = 0; i < state.lyrics.synced.length; i++) {
      if (state.lyrics.synced[i].ms <= ms) active = i; else break;
    }
    $("lyricsBody").querySelectorAll(".lyric-line").forEach((el, i) => el.classList.toggle("active", i === active));
  }
});

function parseLrc(raw) {
  if (!raw) return [];
  const out = [];
  raw.split(/\r?\n/).forEach((line) => {
    const m = line.match(/^\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)$/);
    if (!m) return;
    const ms = (Number(m[1]) * 60 + Number(m[2])) * 1000 + Number((m[3] || "0").padEnd(3, "0").slice(0, 3));
    out.push({ ms, text: m[4].trim() });
  });
  return out.sort((a, b) => a.ms - b.ms);
}

async function loadLyricsForCurrent() {
  const tr = currentTrack();
  if (!tr) return;
  $("lyricsTrackSub").textContent = `${tr.artist} — ${tr.title}`;
  $("lyricsBody").innerHTML = `<div class="infinite-sentinel"><span class="spinner"></span><span>Recherche LRCLIB…</span></div>`;
  try {
    const qs = new URLSearchParams({ artist_name: tr.artist, track_name: tr.title });
    const res = await fetch(`https://lrclib.net/api/get?${qs.toString()}`);
    if (!res.ok) throw new Error();
    const d = await res.json();
    const synced = parseLrc(d.syncedLyrics || "");
    state.lyrics = { synced, plain: d.plainLyrics || "" };
    if (synced.length) {
      $("lyricsBody").innerHTML = synced.map((l) => `<div class="lyric-line" data-ms="${l.ms}">${esc(l.text || "♪")}</div>`).join("");
      $("lyricsBody").querySelectorAll(".lyric-line").forEach((el) => { el.onclick = () => { audioEl.currentTime = Number(el.dataset.ms) / 1000; }; });
    } else if (d.plainLyrics) {
      $("lyricsBody").innerHTML = `<div class="lyric-plain">${esc(d.plainLyrics)}</div>`;
    } else {
      $("lyricsBody").innerHTML = `<div class="muted">Aucune parole trouvée.</div>`;
    }
  } catch {
    $("lyricsBody").innerHTML = `<div class="muted">Aucune parole trouvée pour ce titre.</div>`;
  }
}

$("lyricsToggleBtn").onclick = () => { $("lyricsBackdrop").classList.remove("hidden"); $("lyricsDrawer").classList.remove("hidden"); loadLyricsForCurrent(); };
$("closeLyricsBtn").onclick = $("lyricsBackdrop").onclick = () => { $("lyricsBackdrop").classList.add("hidden"); $("lyricsDrawer").classList.add("hidden"); };

/* Autocomplete */
function closeAutocomplete() { state.acOpen = false; state.acItems = []; acPopover.classList.add("hidden"); }

searchInput.oninput = () => {
  const v = searchInput.value;
  clearSearchBtn.classList.toggle("hidden", !v);
  clearTimeout(acTimer);
  const t = v.trim();
  if (t.length < 2 || t.startsWith("http")) { closeAutocomplete(); return; }
  acTimer = setTimeout(async () => {
    try {
      const [ar, tr] = await Promise.all([
        deezerJsonp(`/search/artist?q=${encodeURIComponent(t)}&limit=4`),
        deezerJsonp(`/search/track?q=${encodeURIComponent(t)}&limit=4`),
      ]);
      if (searchInput.value.trim() !== t) return;
      const flat = [];
      let html = "";
      if ((ar.data || []).length) {
        html += `<div class="ac-group-label">Artistes</div>`;
        ar.data.forEach((raw) => {
          const a = mapDzArtist(raw);
          const i = flat.length; flat.push({ kind: "artist", data: a });
          html += `<button type="button" class="ac-item" data-ac="${i}"><img class="ac-avatar" src="${esc(a.picture)}" /><div class="ac-main"><div class="ac-title">${esc(a.name)}</div><div class="ac-sub mono">${esc(a.fans_text)}</div></div></button>`;
        });
      }
      if ((tr.data || []).length) {
        html += `<div class="ac-group-label">Titres</div>`;
        tr.data.forEach((raw) => {
          const m = mapDzTrack(raw);
          if (!m) return;
          const i = flat.length; flat.push({ kind: "track", data: m });
          html += `<button type="button" class="ac-item" data-ac="${i}"><img class="ac-cover" src="${esc(m.thumbnail)}" /><div class="ac-main"><div class="ac-title">${esc(m.title)}</div><div class="ac-sub">${esc(m.artist)}</div></div></button>`;
        });
      }
      if (!flat.length) { closeAutocomplete(); return; }
      state.acItems = flat; state.acOpen = true;
      acPopover.innerHTML = html; acPopover.classList.remove("hidden");
      acPopover.querySelectorAll("[data-ac]").forEach((b) => {
        b.onmousedown = (ev) => {
          ev.preventDefault();
          const item = state.acItems[Number(b.dataset.ac)];
          closeAutocomplete();
          if (item.kind === "artist") { searchInput.value = item.data.name; openArtist(item.data.id); }
          else { const q = `${item.data.artist} ${item.data.title}`; searchInput.value = q; performSearch(q); }
        };
      });
    } catch {}
  }, 220);
};

searchForm.onsubmit = (e) => { e.preventDefault(); performSearch(searchInput.value); };
clearSearchBtn.onclick = () => { searchInput.value = ""; clearSearchBtn.classList.add("hidden"); closeAutocomplete(); searchInput.focus(); };
document.addEventListener("click", (e) => { if (!searchWrap.contains(e.target)) closeAutocomplete(); });

/* Settings & Optional Local SillonWeb Bridge */
function openSettings() { $("settingsBackdrop").classList.remove("hidden"); $("settingsDrawer").classList.remove("hidden"); }
function closeSettings() { $("settingsBackdrop").classList.add("hidden"); $("settingsDrawer").classList.add("hidden"); }
$("openSettingsBtn").onclick = $("serverStatusPill").onclick = openSettings;
$("closeSettingsBtn").onclick = $("settingsBackdrop").onclick = closeSettings;
$("drawerGoAppsBtn").onclick = () => { closeSettings(); switchNav("apps", false); };
$("topAppsBtn").onclick = () => switchNav("apps", false);

document.querySelectorAll("#themeSegment .seg-btn").forEach((b) => {
  b.onclick = () => {
    state.theme = b.dataset.theme;
    localStorage.setItem(STORAGE_KEYS.theme, state.theme);
    syncChrome();
  };
});

async function testServerBridge(rawUrl, silent = false) {
  const cleaned = (rawUrl || "").trim().replace(/\/+$/, "");
  if (!cleaned) {
    state.serverConnected = false;
    state.serverUrl = "";
    localStorage.removeItem(STORAGE_KEYS.serverUrl);
    syncChrome();
    return;
  }
  try {
    const res = await fetch(`${cleaned}/api/health`);
    const data = await res.json();
    if (data && data.ok) {
      state.serverUrl = cleaned;
      state.serverConnected = true;
      localStorage.setItem(STORAGE_KEYS.serverUrl, cleaned);
      syncChrome();
      if (!silent) toast(`Connecté au serveur PC Sillon (${data.ytdlp_version})`, "success");
      renderStage();
      return;
    }
  } catch {}
  state.serverConnected = false;
  syncChrome();
  if (!silent) toast("Impossible de joindre SillonWeb.exe à cette adresse.", "error");
}

$("testServerBtn").onclick = () => testServerBridge($("serverUrlInput").value, false);
$("clearServerBtn").onclick = () => { testServerBridge("", true); toast("Déconnecté du serveur local."); renderStage(); };

/* Navigation */
function switchNav(nav, autoLoad = true) {
  state.nav = nav;
  if (nav === "discover" && autoLoad && !state.discoverLoaded) {
    syncChrome();
    loadDiscover("for_you", 0, "", "");
    return;
  }
  renderStage();
}

document.querySelectorAll("[data-nav]").forEach((el) => { el.onclick = () => switchNav(el.dataset.nav, true); });
$("brandHome").onclick = () => { state.query = ""; state.tracks = []; state.artistProfile = null; state.importedPlaylist = null; searchInput.value = ""; switchNav("explore", false); };
$("newPlaylistSideBtn").onclick = () => openCreatePlaylistModal();

/* Bootstrap */
syncChrome();
renderStage();
if (state.serverUrl) testServerBridge(state.serverUrl, true);
