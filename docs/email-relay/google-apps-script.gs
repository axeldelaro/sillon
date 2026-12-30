/**
 * MARVIN v16.0 "Studio Core" — 100% Free Serverless Email OTP Relay (Google Apps Script)
 * ======================================================================================
 * - 100% gratuit à vie avec un compte Gmail standard (aucune carte bancaire requise)
 * - Quotas natifs Google MailApp : 100 e-mails/jour (Gmail) ou 1 500/jour (Workspace)
 * - Zéro secret commité : aucune clé API externe nécessaire
 * - Zéro accès au mot de passe ou aux playlists MARVIN (chiffrement de bout en bout côté client)
 *
 * Actions JSON supportées (POST) :
 *   - "register_secret" (alias "register", "store") : enregistre emailHash -> secret chiffré
 *   - "request_otp"     (alias "send_otp", "request_reset") : génère & envoie un code 6 chiffres (TTL 15 min)
 *   - "verify_otp"      (alias "verify", "verify_reset") : vérifie l'OTP (max 5 essais) & renvoie le secret
 *   - "health"          : vérifie que le relais est en ligne
 */

const OTP_TTL_SEC = 900; // 15 minutes
const MAX_OTP_ATTEMPTS = 5;
const RATE_LIMIT_MAX_PER_HOUR = 3;
const RATE_LIMIT_WINDOW_SEC = 3600;
const APP_BRAND = "MARVIN";

function doGet() {
  return jsonResponse({
    ok: true,
    service: "marvin-email-relay",
    provider: "google-apps-script",
    version: "16.0.0",
    free_tier: true,
    quota_remaining: safeRemainingQuota(),
  });
}

function doPost(e) {
  try {
    if (!e || !e.postData || !e.postData.contents) {
      return jsonResponse({ ok: false, error: "Corps JSON manquant." });
    }
    const payload = JSON.parse(e.postData.contents);
    if (!payload || typeof payload !== "object") {
      return jsonResponse({ ok: false, error: "Requête JSON invalide." });
    }

    const action = String(payload.action || "").trim().toLowerCase();

    if (action === "health" || action === "ping") {
      return jsonResponse({
        ok: true,
        service: "marvin-email-relay",
        version: "16.0.0",
        quota_remaining: safeRemainingQuota(),
      });
    }

    if (action === "register_secret" || action === "register" || action === "store") {
      return handleRegisterSecret(payload);
    }

    if (action === "request_otp" || action === "send_otp" || action === "request_reset") {
      return handleRequestOtp(payload);
    }

    if (action === "verify_otp" || action === "verify" || action === "verify_reset") {
      return handleVerifyOtp(payload);
    }

    return jsonResponse({ ok: false, error: "Action non reconnue." });
  } catch (err) {
    return jsonResponse({ ok: false, error: "Erreur interne du relais." });
  }
}

/* =========================================================================
   Handlers
   ========================================================================= */

function handleRegisterSecret(payload) {
  const email = normalizeEmail(payload.email);
  const emailHash = resolveEmailHash(payload, email);
  const secret = String(
    payload.secret || payload.secretCipher || payload.secret_cipher || payload.recovery_cipher || ""
  ).trim();
  const pseudo = sanitizeText(payload.pseudo || "", 48);

  if (!emailHash || emailHash.length < 32) {
    return jsonResponse({ ok: false, error: "Identifiant e-mail invalide." });
  }
  if (!secret || secret.length > 4096) {
    return jsonResponse({ ok: false, error: "Secret de récupération invalide." });
  }

  const props = PropertiesService.getScriptProperties();
  const record = {
    secret: secret,
    pseudo: pseudo,
    updatedAt: Date.now(),
  };
  props.setProperty("sec:" + emailHash, JSON.stringify(record));

  return jsonResponse({
    ok: true,
    registered: true,
  });
}

function handleRequestOtp(payload) {
  const email = normalizeEmail(payload.email);
  if (!isValidEmail(email)) {
    return jsonResponse({ ok: false, error: "Adresse e-mail invalide." });
  }
  const emailHash = resolveEmailHash(payload, email);
  const pseudo = sanitizeText(payload.pseudo || "", 48);
  const lang = String(payload.lang || "fr").toLowerCase() === "en" ? "en" : "fr";

  const cache = CacheService.getScriptCache();
  const rlKey = "rl:" + emailHash;
  const currentCount = parseInt(cache.get(rlKey) || "0", 10) || 0;
  if (currentCount >= RATE_LIMIT_MAX_PER_HOUR) {
    return jsonResponse({
      ok: false,
      error:
        lang === "en"
          ? "Too many requests for this email. Please wait 1 hour."
          : "Trop de demandes pour cette adresse. Veuillez réessayer dans 1 heure.",
    });
  }

  const otp = generateSecure6DigitOtp();
  const salt = Utilities.getUuid().replace(/-/g, "");
  const otpHash = sha256Hex(salt + ":" + otp);
  const expiresAt = Date.now() + OTP_TTL_SEC * 1000;

  const otpRecord = {
    otpHash: otpHash,
    salt: salt,
    attempts: 0,
    expiresAt: expiresAt,
  };
  cache.put("otp:" + emailHash, JSON.stringify(otpRecord), OTP_TTL_SEC);
  cache.put(rlKey, String(currentCount + 1), RATE_LIMIT_WINDOW_SEC);

  const subject =
    lang === "en"
      ? APP_BRAND + " — Password reset code: " + otp
      : APP_BRAND + " — Code de réinitialisation : " + otp;

  const plainBody = buildPlainResetEmail(otp, pseudo, lang);
  const htmlBody = buildHtmlResetEmail(otp, pseudo, lang);

  MailApp.sendEmail({
    to: email,
    subject: subject,
    body: plainBody,
    htmlBody: htmlBody,
    name: APP_BRAND,
  });

  return jsonResponse({
    ok: true,
    sent: true,
    expires_in_sec: OTP_TTL_SEC,
    expiresInSec: OTP_TTL_SEC,
    message:
      lang === "en"
        ? "A 6-digit verification code has been sent to your email."
        : "Un code à 6 chiffres vient d'être envoyé par e-mail.",
  });
}

function handleVerifyOtp(payload) {
  const email = normalizeEmail(payload.email);
  const emailHash = resolveEmailHash(payload, email);
  const cleanOtp = String(payload.otp || payload.code || "").replace(/\s+/g, "").trim();

  if (!emailHash || !/^\d{6}$/.test(cleanOtp)) {
    return jsonResponse({ ok: false, error: "Code à 6 chiffres invalide." });
  }

  const cache = CacheService.getScriptCache();
  const otpKey = "otp:" + emailHash;
  const raw = cache.get(otpKey);
  if (!raw) {
    return jsonResponse({ ok: false, error: "Code expiré ou inexistant. Demandez un nouveau code." });
  }

  let rec;
  try {
    rec = JSON.parse(raw);
  } catch (_) {
    cache.remove(otpKey);
    return jsonResponse({ ok: false, error: "Code invalide." });
  }

  if (!rec || Date.now() > Number(rec.expiresAt || 0)) {
    cache.remove(otpKey);
    return jsonResponse({ ok: false, error: "Ce code a expiré. Demandez un nouveau code." });
  }

  const attempts = Number(rec.attempts || 0);
  if (attempts >= MAX_OTP_ATTEMPTS) {
    cache.remove(otpKey);
    return jsonResponse({ ok: false, error: "Trop de tentatives échouées. Demandez un nouveau code." });
  }

  const candidateHash = sha256Hex(String(rec.salt || "") + ":" + cleanOtp);
  if (!constantTimeEquals(candidateHash, String(rec.otpHash || ""))) {
    const nextAttempts = attempts + 1;
    if (nextAttempts >= MAX_OTP_ATTEMPTS) {
      cache.remove(otpKey);
      return jsonResponse({ ok: false, error: "Trop de tentatives échouées. Code annulé." });
    }
    rec.attempts = nextAttempts;
    const remSec = Math.max(10, Math.ceil((Number(rec.expiresAt) - Date.now()) / 1000));
    cache.put(otpKey, JSON.stringify(rec), remSec);
    return jsonResponse({
      ok: false,
      error: "Code incorrect (" + (MAX_OTP_ATTEMPTS - nextAttempts) + " essai(s) restant(s)).",
    });
  }

  // Single-use: invalidate immediately on success
  cache.remove(otpKey);

  // Retrieve registered client-encrypted secret if stored
  const props = PropertiesService.getScriptProperties();
  const storedRaw = props.getProperty("sec:" + emailHash);
  let storedSecret = "";
  let storedPseudo = "";
  if (storedRaw) {
    try {
      const parsed = JSON.parse(storedRaw);
      storedSecret = String(parsed.secret || "");
      storedPseudo = String(parsed.pseudo || "");
    } catch (_) {}
  }

  return jsonResponse({
    ok: true,
    verified: true,
    secret: storedSecret,
    secretCipher: storedSecret,
    secret_cipher: storedSecret,
    pseudo: storedPseudo,
    message: "Code vérifié.",
  });
}

/* =========================================================================
   Crypto, Validation & Branded Email Templates
   ========================================================================= */

function normalizeEmail(raw) {
  return String(raw || "").trim().toLowerCase();
}

function isValidEmail(email) {
  if (!email || email.length > 254) return false;
  return /^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+$/i.test(email);
}

function sanitizeText(val, maxLen) {
  return String(val || "").replace(/[<>"]/g, "").trim().slice(0, maxLen || 64);
}

function resolveEmailHash(payload, normalizedEmail) {
  const provided = String(payload.email_hash || payload.emailHash || "").trim().toLowerCase();
  if (/^[a-f0-9]{64}$/.test(provided)) return provided;
  if (normalizedEmail) {
    return sha256Hex("MARVIN:CLOUD:V2:EMAIL:" + normalizedEmail);
  }
  return "";
}

function sha256Hex(str) {
  const bytes = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, String(str), Utilities.Charset.UTF_8);
  return bytesToHex(bytes);
}

function bytesToHex(bytes) {
  let out = "";
  for (let i = 0; i < bytes.length; i++) {
    const v = (bytes[i] + 256) % 256;
    out += (v < 16 ? "0" : "") + v.toString(16);
  }
  return out;
}

function generateSecure6DigitOtp() {
  // HMAC-SHA256 DRBG mixing multiple independent UUIDv4 tokens + high-res time + Math.random
  const seed = Utilities.getUuid() + "|" + Utilities.getUuid() + "|" + Date.now() + "|" + Math.random();
  const key = Utilities.getUuid() + "|" + Utilities.getUuid();
  const mac = Utilities.computeHmacSha256Signature(seed, key);
  const b0 = (mac[0] + 256) % 256;
  const b1 = (mac[1] + 256) % 256;
  const b2 = (mac[2] + 256) % 256;
  const b3 = (mac[3] + 256) % 256;
  const u32 = (((b0 << 24) | (b1 << 16) | (b2 << 8) | b3) >>> 0);
  const code = u32 % 1000000;
  return ("000000" + String(code)).slice(-6);
}

function constantTimeEquals(a, b) {
  const sa = String(a || "");
  const sb = String(b || "");
  if (sa.length !== sb.length || sa.length === 0) return false;
  let diff = 0;
  for (let i = 0; i < sa.length; i++) {
    diff |= sa.charCodeAt(i) ^ sb.charCodeAt(i);
  }
  return diff === 0;
}

function safeRemainingQuota() {
  try {
    return MailApp.getRemainingDailyQuota();
  } catch (_) {
    return -1;
  }
}

function jsonResponse(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}

function buildPlainResetEmail(otp, pseudo, lang) {
  const who = pseudo ? " (" + pseudo + ")" : "";
  if (lang === "en") {
    return (
      "Hello" +
      who +
      ",\n\n" +
      "Here is your 6-digit MARVIN password reset code:\n\n" +
      "    " +
      otp +
      "\n\n" +
      "This code expires in 15 minutes and can only be used once.\n" +
      "If you did not request this reset, you can safely ignore this email.\n"
    );
  }
  return (
    "Bonjour" +
    who +
    ",\n\n" +
    "Voici votre code à 6 chiffres pour réinitialiser le mot de passe de votre compte MARVIN :\n\n" +
    "    " +
    otp +
    "\n\n" +
    "Ce code expire dans 15 minutes et est à usage unique.\n" +
    "Si vous n'êtes pas à l'origine de cette demande, ignorez simplement ce message.\n"
  );
}

function buildHtmlResetEmail(otp, pseudo, lang) {
  const greeting =
    lang === "en"
      ? "Hello" + (pseudo ? " <strong>" + escapeHtml(pseudo) + "</strong>" : "") + ","
      : "Bonjour" + (pseudo ? " <strong>" + escapeHtml(pseudo) + "</strong>" : "") + ",";
  const intro =
    lang === "en"
      ? "Use the 6-digit verification code below to reset your MARVIN account password:"
      : "Saisissez le code de vérification à 6 chiffres ci-dessous dans MARVIN pour réinitialiser votre mot de passe :";
  const expiry =
    lang === "en"
      ? "Valid for 15 minutes · Single use · Max 5 attempts."
      : "Valable 15 minutes · Usage unique · 5 essais maximum.";
  const footer =
    lang === "en"
      ? "If you did not request this reset, you can safely ignore this message. Your library remains end-to-end encrypted."
      : "Si vous n'êtes pas à l'origine de cette demande, ignorez simplement cet e-mail. Votre bibliothèque reste chiffrée de bout en bout.";

  return (
    '<!DOCTYPE html><html><body style="margin:0;padding:24px;background:#0b0d12;font-family:-apple-system,Segoe UI,Roboto,sans-serif;color:#eef2f7;">' +
    '<div style="max-width:460px;margin:0 auto;background:#131722;border:1px solid #242b3d;border-radius:16px;padding:28px;">' +
    '<div style="font-size:13px;font-weight:800;letter-spacing:0.16em;color:#4f9fff;margin-bottom:16px;">MARVIN · STUDIO CORE</div>' +
    '<p style="margin:0 0 12px;font-size:15px;line-height:1.5;color:#eef2f7;">' +
    greeting +
    "</p>" +
    '<p style="margin:0 0 20px;font-size:14px;line-height:1.5;color:#a8b3c7;">' +
    intro +
    "</p>" +
    '<div style="text-align:center;padding:18px;border-radius:12px;background:#0b0d12;border:1px solid #2d3850;font-family:Consolas,Menlo,monospace;font-size:32px;font-weight:800;letter-spacing:0.28em;color:#ffffff;">' +
    escapeHtml(otp) +
    "</div>" +
    '<p style="margin:16px 0 0;font-size:12px;color:#7e8ca6;text-align:center;">' +
    expiry +
    "</p>" +
    '<hr style="border:none;border-top:1px solid #22293a;margin:22px 0;" />' +
    '<p style="margin:0;font-size:12px;line-height:1.5;color:#6e7b94;">' +
    footer +
    "</p>" +
    "</div></body></html>"
  );
}

function escapeHtml(s) {
  return String(s || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}
