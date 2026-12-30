/**
 * MARVIN v16.0 "Studio Core" — 100% Free Serverless Email OTP Relay (Cloudflare Worker)
 * =====================================================================================
 * - Cloudflare Workers Free Tier : 100 000 requêtes / jour + Workers KV Free (0 €)
 * - Envoi d'e-mails 100% gratuit via Brevo (300 e-mails/jour, sans CB) OU Resend (100/jour)
 * - Zéro secret dans le code : les clés sont injectées via `wrangler secret put`
 *
 * Bindings requis (wrangler.toml / Dashboard Cloudflare) :
 *   - KV Namespace : `MARVIN_RELAY_KV`
 *   - Secrets (au choix) :
 *       Option A (Recommandée, 300/j gratuit, zéro CB) : `BREVO_API_KEY` + `MAIL_FROM`
 *       Option B (100/j gratuit)                       : `RESEND_API_KEY` + `MAIL_FROM`
 */

const OTP_TTL_SEC = 900; // 15 minutes
const MAX_OTP_ATTEMPTS = 5;
const EMAIL_RATE_LIMIT_MAX = 3; // max 3 OTP / hour / email
const IP_RATE_LIMIT_MAX = 12; // max 12 OTP / hour / IP
const RATE_WINDOW_SEC = 3600;

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders() });
    }

    if (request.method === "GET") {
      return jsonRes({
        ok: true,
        service: "marvin-email-relay",
        provider: "cloudflare-worker",
        version: "16.0.0",
        free_tier: true,
        mail_provider: env.BREVO_API_KEY ? "brevo" : env.RESEND_API_KEY ? "resend" : "unconfigured",
      });
    }

    if (request.method !== "POST") {
      return jsonRes({ ok: false, error: "Méthode non autorisée." }, 405);
    }

    if (!env.MARVIN_RELAY_KV) {
      return jsonRes({ ok: false, error: "Binding KV MARVIN_RELAY_KV manquant." }, 500);
    }

    let payload;
    try {
      payload = await request.json();
    } catch (_) {
      return jsonRes({ ok: false, error: "JSON invalide." }, 400);
    }

    if (!payload || typeof payload !== "object") {
      return jsonRes({ ok: false, error: "Requête invalide." }, 400);
    }

    const action = String(payload.action || "").trim().toLowerCase();
    const clientIp = request.headers.get("CF-Connecting-IP") || "unknown";

    try {
      if (action === "health" || action === "ping") {
        return jsonRes({ ok: true, service: "marvin-email-relay", version: "16.0.0" });
      }
      if (action === "register_secret" || action === "register" || action === "store") {
        return await handleRegisterSecret(payload, env);
      }
      if (action === "request_otp" || action === "send_otp" || action === "request_reset") {
        return await handleRequestOtp(payload, env, clientIp);
      }
      if (action === "verify_otp" || action === "verify" || action === "verify_reset") {
        return await handleVerifyOtp(payload, env);
      }
      return jsonRes({ ok: false, error: "Action non reconnue." }, 400);
    } catch (err) {
      return jsonRes({ ok: false, error: "Erreur interne du relais." }, 500);
    }
  },
};

/* =========================================================================
   Handlers
   ========================================================================= */

async function handleRegisterSecret(payload, env) {
  const email = normalizeEmail(payload.email);
  const emailHash = await resolveEmailHash(payload, email);
  const secret = String(
    payload.secret || payload.secretCipher || payload.secret_cipher || payload.recovery_cipher || ""
  ).trim();
  const pseudo = sanitizeText(payload.pseudo || "", 48);

  if (!emailHash || emailHash.length < 32) {
    return jsonRes({ ok: false, error: "Identifiant e-mail invalide." }, 400);
  }
  if (!secret || secret.length > 4096) {
    return jsonRes({ ok: false, error: "Secret de récupération invalide." }, 400);
  }

  await env.MARVIN_RELAY_KV.put(
    `sec:${emailHash}`,
    JSON.stringify({ secret, pseudo, updatedAt: Date.now() })
  );

  return jsonRes({ ok: true, registered: true });
}

async function handleRequestOtp(payload, env, clientIp) {
  const email = normalizeEmail(payload.email);
  if (!isValidEmail(email)) {
    return jsonRes({ ok: false, error: "Adresse e-mail invalide." }, 400);
  }

  const emailHash = await resolveEmailHash(payload, email);
  const pseudo = sanitizeText(payload.pseudo || "", 48);
  const lang = String(payload.lang || "fr").toLowerCase() === "en" ? "en" : "fr";

  // Per-email and per-IP rolling rate limiting
  const emailRlKey = `rl:email:${emailHash}`;
  const ipHash = await sha256Hex(`ip:${clientIp}`);
  const ipRlKey = `rl:ip:${ipHash}`;

  const [emailCountRaw, ipCountRaw] = await Promise.all([
    env.MARVIN_RELAY_KV.get(emailRlKey),
    env.MARVIN_RELAY_KV.get(ipRlKey),
  ]);
  const emailCount = parseInt(emailCountRaw || "0", 10) || 0;
  const ipCount = parseInt(ipCountRaw || "0", 10) || 0;

  if (emailCount >= EMAIL_RATE_LIMIT_MAX || ipCount >= IP_RATE_LIMIT_MAX) {
    return jsonRes(
      {
        ok: false,
        error:
          lang === "en"
            ? "Too many verification requests. Please try again in 1 hour."
            : "Trop de demandes de code. Veuillez réessayer dans 1 heure.",
      },
      429
    );
  }

  const otp = generateCsprng6DigitOtp();
  const salt = randomHex(16);
  const otpHash = await sha256Hex(`${salt}:${otp}`);
  const expiresAt = Date.now() + OTP_TTL_SEC * 1000;

  await Promise.all([
    env.MARVIN_RELAY_KV.put(
      `otp:${emailHash}`,
      JSON.stringify({ otpHash, salt, attempts: 0, expiresAt }),
      { expirationTtl: OTP_TTL_SEC }
    ),
    env.MARVIN_RELAY_KV.put(emailRlKey, String(emailCount + 1), { expirationTtl: RATE_WINDOW_SEC }),
    env.MARVIN_RELAY_KV.put(ipRlKey, String(ipCount + 1), { expirationTtl: RATE_WINDOW_SEC }),
  ]);

  const subject =
    lang === "en"
      ? `MARVIN — Password reset code: ${otp}`
      : `MARVIN — Code de réinitialisation : ${otp}`;
  const textBody = buildPlainResetEmail(otp, pseudo, lang);
  const htmlBody = buildHtmlResetEmail(otp, pseudo, lang);

  const sentOk = await sendViaFreeProvider(env, email, subject, textBody, htmlBody);
  if (!sentOk) {
    return jsonRes(
      { ok: false, error: "Fournisseur d'envoi non configuré ou temporairement indisponible." },
      502
    );
  }

  return jsonRes({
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

async function handleVerifyOtp(payload, env) {
  const email = normalizeEmail(payload.email);
  const emailHash = await resolveEmailHash(payload, email);
  const cleanOtp = String(payload.otp || payload.code || "").replace(/\s+/g, "").trim();

  if (!emailHash || !/^\d{6}$/.test(cleanOtp)) {
    return jsonRes({ ok: false, error: "Code à 6 chiffres invalide." }, 400);
  }

  const otpKey = `otp:${emailHash}`;
  const raw = await env.MARVIN_RELAY_KV.get(otpKey);
  if (!raw) {
    return jsonRes({ ok: false, error: "Code expiré ou inexistant. Demandez un nouveau code." }, 400);
  }

  let rec;
  try {
    rec = JSON.parse(raw);
  } catch (_) {
    await env.MARVIN_RELAY_KV.delete(otpKey);
    return jsonRes({ ok: false, error: "Code invalide." }, 400);
  }

  if (!rec || Date.now() > Number(rec.expiresAt || 0)) {
    await env.MARVIN_RELAY_KV.delete(otpKey);
    return jsonRes({ ok: false, error: "Ce code a expiré. Demandez un nouveau code." }, 400);
  }

  const attempts = Number(rec.attempts || 0);
  if (attempts >= MAX_OTP_ATTEMPTS) {
    await env.MARVIN_RELAY_KV.delete(otpKey);
    return jsonRes({ ok: false, error: "Trop de tentatives échouées. Demandez un nouveau code." }, 429);
  }

  const candidateHash = await sha256Hex(`${rec.salt || ""}:${cleanOtp}`);
  if (!constantTimeEquals(candidateHash, String(rec.otpHash || ""))) {
    const nextAttempts = attempts + 1;
    if (nextAttempts >= MAX_OTP_ATTEMPTS) {
      await env.MARVIN_RELAY_KV.delete(otpKey);
      return jsonRes({ ok: false, error: "Trop de tentatives échouées. Code annulé." }, 429);
    }
    rec.attempts = nextAttempts;
    const remSec = Math.max(60, Math.ceil((Number(rec.expiresAt) - Date.now()) / 1000));
    await env.MARVIN_RELAY_KV.put(otpKey, JSON.stringify(rec), { expirationTtl: remSec });
    return jsonRes(
      { ok: false, error: `Code incorrect (${MAX_OTP_ATTEMPTS - nextAttempts} essai(s) restant(s)).` },
      400
    );
  }

  // Single-use OTP: delete immediately
  await env.MARVIN_RELAY_KV.delete(otpKey);

  let storedSecret = "";
  let storedPseudo = "";
  const storedRaw = await env.MARVIN_RELAY_KV.get(`sec:${emailHash}`);
  if (storedRaw) {
    try {
      const parsed = JSON.parse(storedRaw);
      storedSecret = String(parsed.secret || "");
      storedPseudo = String(parsed.pseudo || "");
    } catch (_) {}
  }

  return jsonRes({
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
   Free Email Providers (Brevo 300/day Free No-CC | Resend 100/day Free)
   ========================================================================= */

async function sendViaFreeProvider(env, toEmail, subject, textBody, htmlBody) {
  const fromEmail = String(env.MAIL_FROM || "").trim();
  const fromName = String(env.MAIL_FROM_NAME || "MARVIN").trim();

  // Option A: Brevo Free Tier (300 emails/day, zero credit card)
  if (env.BREVO_API_KEY && fromEmail) {
    const resp = await fetch("https://api.brevo.com/v3/smtp/email", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "api-key": env.BREVO_API_KEY,
      },
      body: JSON.stringify({
        sender: { name: fromName, email: fromEmail },
        to: [{ email: toEmail }],
        subject,
        textContent: textBody,
        htmlContent: htmlBody,
      }),
    });
    return resp.ok;
  }

  // Option B: Resend Free Tier (100 emails/day)
  if (env.RESEND_API_KEY) {
    const sender = fromEmail ? `${fromName} <${fromEmail}>` : "MARVIN <onboarding@resend.dev>";
    const resp = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${env.RESEND_API_KEY}`,
      },
      body: JSON.stringify({
        from: sender,
        to: [toEmail],
        subject,
        text: textBody,
        html: htmlBody,
      }),
    });
    return resp.ok;
  }

  return false;
}

/* =========================================================================
   Web Crypto CSPRNG, Hashing & Email Templates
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

async function resolveEmailHash(payload, normalizedEmail) {
  const provided = String(payload.email_hash || payload.emailHash || "").trim().toLowerCase();
  if (/^[a-f0-9]{64}$/.test(provided)) return provided;
  if (normalizedEmail) {
    return await sha256Hex(`MARVIN:CLOUD:V2:EMAIL:${normalizedEmail}`);
  }
  return "";
}

async function sha256Hex(str) {
  const data = new TextEncoder().encode(String(str));
  const buf = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function randomHex(byteLen) {
  const arr = new Uint8Array(byteLen);
  crypto.getRandomValues(arr);
  return Array.from(arr)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function generateCsprng6DigitOtp() {
  // Unbiased CSPRNG rejection sampling in [0, 999999]
  const limit = Math.floor(0x100000000 / 1000000) * 1000000;
  const buf = new Uint32Array(1);
  let val = 0;
  do {
    crypto.getRandomValues(buf);
    val = buf[0];
  } while (val >= limit);
  return String(val % 1000000).padStart(6, "0");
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

function corsHeaders() {
  return {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type",
  };
}

function jsonRes(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      ...corsHeaders(),
    },
  });
}

function escapeHtml(s) {
  return String(s || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function buildPlainResetEmail(otp, pseudo, lang) {
  const who = pseudo ? ` (${pseudo})` : "";
  if (lang === "en") {
    return (
      `Hello${who},\n\n` +
      `Here is your 6-digit MARVIN password reset code:\n\n` +
      `    ${otp}\n\n` +
      `This code expires in 15 minutes and can only be used once.\n` +
      `If you did not request this reset, you can safely ignore this email.\n`
    );
  }
  return (
    `Bonjour${who},\n\n` +
    `Voici votre code à 6 chiffres pour réinitialiser le mot de passe de votre compte MARVIN :\n\n` +
    `    ${otp}\n\n` +
    `Ce code expire dans 15 minutes et est à usage unique.\n` +
    `Si vous n'êtes pas à l'origine de cette demande, ignorez simplement ce message.\n`
  );
}

function buildHtmlResetEmail(otp, pseudo, lang) {
  const greeting =
    lang === "en"
      ? `Hello${pseudo ? ` <strong>${escapeHtml(pseudo)}</strong>` : ""},`
      : `Bonjour${pseudo ? ` <strong>${escapeHtml(pseudo)}</strong>` : ""},`;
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

  return `<!DOCTYPE html><html><body style="margin:0;padding:24px;background:#0b0d12;font-family:-apple-system,Segoe UI,Roboto,sans-serif;color:#eef2f7;">
  <div style="max-width:460px;margin:0 auto;background:#131722;border:1px solid #242b3d;border-radius:16px;padding:28px;">
    <div style="font-size:13px;font-weight:800;letter-spacing:0.16em;color:#4f9fff;margin-bottom:16px;">MARVIN · STUDIO CORE</div>
    <p style="margin:0 0 12px;font-size:15px;line-height:1.5;color:#eef2f7;">${greeting}</p>
    <p style="margin:0 0 20px;font-size:14px;line-height:1.5;color:#a8b3c7;">${intro}</p>
    <div style="text-align:center;padding:18px;border-radius:12px;background:#0b0d12;border:1px solid #2d3850;font-family:Consolas,Menlo,monospace;font-size:32px;font-weight:800;letter-spacing:0.28em;color:#ffffff;">${escapeHtml(otp)}</div>
    <p style="margin:16px 0 0;font-size:12px;color:#7e8ca6;text-align:center;">${expiry}</p>
    <hr style="border:none;border-top:1px solid #22293a;margin:22px 0;" />
    <p style="margin:0;font-size:12px;line-height:1.5;color:#6e7b94;">${footer}</p>
  </div></body></html>`;
}
