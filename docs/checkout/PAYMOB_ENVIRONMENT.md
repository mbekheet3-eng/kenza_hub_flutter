# Paymob environment selection

Paymob is enabled in **test mode only** during the trial phase (2026-12-09).
Account review/live activation is still pending at Paymob, so no real money
can move yet.

## Setting

Edge Function secret, per Supabase project:

```text
PAYMOB_ENVIRONMENT=test   # or: live
```

- Paymob uses one API host (`accept.paymob.com`); the **keys** decide test
  vs live. The setting is a guard: `test` refuses live keys and `live`
  refuses test keys (`paymob_environment_key_mismatch`).
- Unset defaults to `test`. Any other value fails closed with HTTP 503.
- Both `paymob-checkout` and `paymob-webhook` read the same setting.

## Integration

- Card integration (UIG, unified checkout): `6084713`, sent to Paymob as a
  **number** in `payment_methods`, never as a string.
- `6084711` (VPC) is the legacy integration and is not used by the
  intention/unified-checkout flow.
- The per-intention `notification_url` points at the project's own
  `paymob-webhook` function, so no dashboard webhook change is needed for
  trials. HMAC is verified in-function.

## Current state (2026-12-09)

- TEST: `PAYMOB_ENVIRONMENT=test`, integration `6084713`, test keys present
  (names verified only), functions deployed.
- PROD: `PAYMOB_ENVIRONMENT=test`, integration `6084713`, functions
  deployed, but **no Paymob keys yet** — checkout fails closed with
  `paymob_not_configured` until the owner places test keys
  (`PAYMOB_SECRET_KEY`, `PAYMOB_PUBLIC_KEY`, `PAYMOB_HMAC_SECRET`) in PROD
  secrets for a PROD trial, or live keys at launch.
- The app pay-now button still routes to Kashier; switching the app to
  Paymob is a separate app change.

## Switching to live (launch)

Requires Paymob live approval, live integration ID + live keys placed by
the owner, then `PAYMOB_ENVIRONMENT=live`. No app rebuild for the server
switch itself.
