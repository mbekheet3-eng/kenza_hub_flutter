# Kashier environment selection

Kashier's environment is an explicit **server-side choice**, independent of
which Supabase project hosts the Edge Functions. During trials, the PROD
project may talk to Kashier **test** with the default/test keys; this is not
forced to Kashier live just because the database is PROD.

## Setting

Edge Function secret, per Supabase project:

```text
KASHIER_ENVIRONMENT=test   # or: live
```

- `test` → `https://test-api.kashier.io` (default/test keys, no real money)
- `live` → `https://api.kashier.io` (live keys, real money)
- Unset → defaults to `test` (safe default: no real money by accident)
- Any other value → both `kashier-checkout` and `kashier-webhook` fail closed
  with HTTP 503 instead of guessing.

Both functions read the same setting, so checkout and webhook stay in sync.

## Current state (2026-12-09, trial phase)

- TEST project (`kenza-hub-test`): `KASHIER_ENVIRONMENT=test`
- PROD project (`kenza-hub-marketplace`): `KASHIER_ENVIRONMENT=test`, using
  Kashier default/test keys for trials. Payments marked paid in this mode are
  simulated and must be distinguished/cleaned up; no real money moves.

## Switching to live (launch)

Launch requires **both**:

1. Kashier live approval and live keys placed by the owner in PROD secrets
   (`KASHIER_MID`, `KASHIER_API_KEY`, `KASHIER_SECRET_KEY`), and
2. `KASHIER_ENVIRONMENT=live` in PROD.

Change it in Supabase Dashboard → project → Edge Functions → Secrets, or via
the Management API. No app rebuild is needed; the next checkout session uses
the new environment. Never set `live` while test keys are in place (Kashier
live rejects them), and never set `test` after real customers pay live.
