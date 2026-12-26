# Movie Roulette Tuesday Community Backend (Phase A)

Cloudflare Workers + D1 backend for Movie Roulette Tuesday 1.4+ (iOS, iPadOS, tvOS, Android).

## Constraints
- **Strictly $0 free tier:** Workers + D1 on `*.workers.dev` + private `/admin/queue` behind Cloudflare Access.
- **No custom domain, no R2, no `send_email`, and no in-app voice notes.**
- **Cloudflare Account ID:** `969a32a4f854e2cc963ea363e58af093`
- **Shared Contract:** `contract/openapi.yaml` and `contract/vectors.json` (kept byte-for-byte in sync with `/workspace/mrt-shared/backend/`).

## Local Development & Tests
```bash
cd backend
npm install
npm run typecheck
npm test
```

## One-Time Production Setup (Do Not Commit Secrets)
1. Create the D1 database and put its `database_id` into `wrangler.jsonc`:
   ```bash
   npx wrangler d1 create mrt-community
   npx wrangler d1 migrations apply mrt-community --remote
   ```
2. Set required Worker secrets (never stored in git or `wrangler.jsonc`):
   ```bash
   # Random 32-byte hex pepper for hashing install hashes
   openssl rand -hex 32 | npx wrangler secret put PEPPER

   # CloudKit Server-to-Server read credentials (for pre-1.4 iOS import cron)
   npx wrangler secret put CK_KEY_ID
   npx wrangler secret put CK_PRIVATE_KEY < /path/to/eckey.pem
   ```
3. Protect `/admin/*` with **Cloudflare Zero Trust Access** (Self-hosted application on `https://mrt-community.<subdomain>.workers.dev/admin/*`, allow only the show owner email). Optionally set `CF_ACCESS_TEAM_DOMAIN`, `CF_ACCESS_AUD`, and `CF_ACCESS_ALLOWED_EMAILS` for JWT signature + email allowlist verification inside the Worker.
4. Deploy:
   ```bash
   npx wrangler deploy
   ```
