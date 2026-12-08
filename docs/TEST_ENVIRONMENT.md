# Kenza Supabase Test Environment

This document describes the isolated TEST backend and Android app identity.

## Test project

- Project: `kenza-hub-test`
- Project ref: `zmsqdmctgmquxfnyzzvl`
- Region: `eu-central-1`
- API URL: `https://zmsqdmctgmquxfnyzzvl.supabase.co`
- Client key: use only this project's **publishable** key. Never use a service-role or secret key in Flutter, Git, CI build arguments, or any public client.

## Environment guard

The Flutter app reads these compile-time values:

- `APP_ENV`: `test` or `prod`
- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `AUTH_REDIRECT_URL`

Startup rejects a URL that does not match the explicitly selected environment:

- `test` accepts only `zmsqdmctgmquxfnyzzvl.supabase.co`.
- `prod` accepts only `mxdcfewkajwvtwtjoeia.supabase.co`.

Unknown environment names, HTTP URLs, and cross-environment URLs are rejected.

## Android application identity

- TEST Debug application ID: `com.kenza.hub.test`
- Production Release application ID: `com.kenza.hub`
- TEST OAuth callback: `com.kenza.hub.test://login-callback/`
- Production OAuth callback: `com.kenza.hub://login-callback/`

The TEST app can be installed beside the production app. The TEST build uses a visible `Kenza TEST` label.

Add the TEST OAuth callback to the TEST Supabase project's Authentication → URL Configuration → Redirect URLs before testing Google/Apple OAuth or any flow that returns through the callback.

## GitHub Actions

The **Build Debug APK** workflow is manual-only and is restricted to `integration/checkout-real-main-20261207`. It:

1. Verifies the selected branch and exact TEST Supabase URL/key.
2. Builds with `APP_ENV=test`.
3. Uses the `.test` Android application ID and TEST OAuth callback.
4. Uploads a TEST-only Debug APK.

The workflow does not build or deploy a production APK. The separate Release workflow remains on the production Supabase project and the production Android application ID.

## Firebase boundary

The repository currently contains a Firebase Android registration for the production package `com.kenza.hub` only. The TEST package is different, so the TEST Debug build deliberately skips the Google Services processing task. Firebase Analytics, Remote Config, and FCM are therefore disabled in TEST until a separate TEST Android app is registered in a non-production Firebase project and its matching `google-services.json` is provisioned.

Do not reuse the production Firebase registration or production FCM credentials for TEST.

## Backend readiness

The test database schema, non-personal reference data, storage buckets/policies, and Edge Functions have been provisioned. Some Edge Functions still need their own test-only provider secrets before their external integrations can work:

- `GEMINI_API_KEY`
- `GEMINI_TRANSLATION_API_KEY`
- `GEMINI_PRODUCT_AI_API_KEY`
- `ORS_API_KEY`
- `FIREBASE_SERVICE_ACCOUNT_JSON`
- `SUPABASE_SECRET_KEYS`

Configure these only in the **test project's** Edge Function secrets. Do not copy production secret values unless you explicitly choose to authorize that later.

## Safety boundaries

- Production Supabase project and production database remain unchanged.
- No production users, profiles, listings, orders, chats, or other user-generated records were copied.
- No production database migrations or deployments are run from this branch.
- Do not merge this branch into `main` or the production implementation branch without explicit review and approval.
