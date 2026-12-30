# Relais E-mail OTP 100 % Gratuit pour MARVIN v16.0 (« Studio Core »)

Ce dossier contient le kit de déploiement clé-en-main pour activer l'envoi automatique de **codes à 6 chiffres par e-mail (Mot de passe oublié)** dans MARVIN Windows et Android, **sans aucun service payant**, **sans carte bancaire**, et **sans jamais exposer de secret sur GitHub**.

> **Confidentialité Zero-Knowledge :** le relais ne voit **jamais** votre mot de passe, ni vos playlists, ni votre bibliothèque. Il stocke uniquement un secret de récupération chiffré associé au hash SHA-256 de l'adresse e-mail et ne le délivre qu'après vérification du code à 6 chiffres (TTL 15 min, usage unique, max 5 essais, anti-spam 3 codes/heure).

---

## Option A — Google Apps Script + Gmail (Recommandée · 60 secondes · 0 € · Sans CB)

Idéal pour un usage personnel ou familial : fonctionne gratuitement à vie avec n'importe quel compte Gmail (`100 e-mails/jour` sur Gmail gratuit, `1 500 e-mails/jour` sur Google Workspace), **sans créer de compte tiers ni entrer de carte bancaire**.

### Étapes (60 secondes)

1. Ouvrez [script.google.com](https://script.google.com) et cliquez sur **Nouveau projet**.
2. Renommez le projet en `MARVIN Email Relay`.
3. Supprimez le contenu par défaut de `Code.gs` et collez l'intégralité du fichier [`google-apps-script.gs`](./google-apps-script.gs).
4. Cliquez sur **Enregistrer** (`Ctrl+S`).
5. Cliquez sur **Déployer** → **Nouveau déploiement** :
   - Type : **Application Web**
   - Exécuter en tant que : **Moi**
   - Qui a accès : **Tout le monde**
6. Cliquez sur **Déployer**, puis autorisez l'envoi d'e-mails Gmail pour votre propre script.
7. Copiez l'**URL de l'application Web** (`https://script.google.com/macros/s/.../exec`).
8. **Test rapide :** ouvrez cette URL dans votre navigateur — vous devez voir :
   ```json
   {"ok":true,"service":"marvin-email-relay","provider":"google-apps-script","version":"16.0.0","free_tier":true}
   ```
9. Dans **MARVIN** (Windows ou Android) : ouvrez **Compte MARVIN → Configuration Relais E-mail 100 % Gratuit**, collez votre URL et cliquez sur **Enregistrer**.

C'est tout ! Vos réinitialisations par code à 6 chiffres fonctionnent immédiatement.

---

## Option B — Cloudflare Workers + KV + Brevo / Resend (Jusqu'à 300 e-mails/jour · 0 € · Sans CB)

Idéal pour un partage communautaire ou un volume plus important (`100 000 requêtes/jour` gratuites sur Cloudflare Workers + `300 e-mails/jour` gratuits sur Brevo sans carte bancaire, ou `100/jour` sur Resend).

### Étapes

1. Créez un compte gratuit sur [dash.cloudflare.com](https://dash.cloudflare.com) et un compte gratuit sur [brevo.com](https://www.brevo.com) (ou [resend.com](https://resend.com)).
2. Créez un espace **Workers KV** nommé `MARVIN_RELAY_KV`.
3. Déployez [`cloudflare-worker.js`](./cloudflare-worker.js) via le tableau de bord Cloudflare ou Wrangler :
   ```bash
   npx wrangler kv namespace create MARVIN_RELAY_KV
   npx wrangler deploy cloudflare-worker.js --name marvin-email-relay
   ```
4. Injectez vos clés en tant que **Secrets Cloudflare** (jamais dans le code source !) :
   ```bash
   # Option Brevo (300 e-mails/jour gratuits, sans CB)
   npx wrangler secret put BREVO_API_KEY
   npx wrangler secret put MAIL_FROM

   # OU Option Resend (100 e-mails/jour gratuits)
   npx wrangler secret put RESEND_API_KEY
   npx wrangler secret put MAIL_FROM
   ```
5. Liez le namespace KV `MARVIN_RELAY_KV` au Worker dans **Settings → Bindings**.
6. Copiez l'URL `https://marvin-email-relay.<votre-sous-domaine>.workers.dev` dans **MARVIN → Compte MARVIN → Configuration Relais E-mail**.

---

## Option C — Zéro déploiement (SMTP personnel gratuit ou Kit `mailto:`)

Si vous ne souhaitez déployer aucun script :
- **SMTP personnel gratuit :** dans **Compte MARVIN → Configuration Relais E-mail**, renseignez simplement votre serveur SMTP TLS gratuit (ex. Gmail avec mot de passe d'application, Brevo SMTP, Outlook, Proton Bridge). Vos identifiants restent chiffrés localement par Windows DPAPI / Android Keystore.
- **Mode 100 % autonome (`mailto:`) :** même sans aucune configuration, MARVIN génère votre **Kit de Récupération** pré-rempli dans votre application e-mail, ainsi que votre clé de secours `MRV-XXXX-XXXX` valable hors ligne sur Windows et Android.

---

## Protocole JSON unifié (Windows & Android)

Toutes les requêtes utilisent `POST` avec `Content-Type: application/json` :

| Action | Champs d'entrée | Réponse JSON |
| --- | --- | --- |
| `register_secret` | `email`, `email_hash`, `pseudo`, `secret` | `{"ok": true, "registered": true}` |
| `request_otp` | `email`, `email_hash`, `pseudo`, `lang?` | `{"ok": true, "sent": true, "expires_in_sec": 900}` |
| `verify_otp` | `email`, `email_hash`, `otp` | `{"ok": true, "verified": true, "secret": "...", "pseudo": "..."}` |
| `GET /` | *(aucun)* | `{"ok": true, "service": "marvin-email-relay", "version": "16.0.0"}` |
