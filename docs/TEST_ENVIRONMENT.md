# Kenza Supabase Test Environment

This document describes the isolated development backend for the Flutter app.

## Test project

- Project: `kenza-hub-test`
- Project ref: `zmsqdmctgmquxfnyzzvl`
- Region: `eu-central-1`
- API URL: `https://zmsqdmctgmquxfnyzzvl.supabase.co`
- API key: use the project's **publishable** key (or legacy anon key only for compatibility).

Never put a Supabase `service_role` key or secret API key in Flutter, Git, CI build arguments, or any public client.

## Flutter configuration

The app already reads these compile-time values in `lib/main.dart`:

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`

For a local test build, pass the test project's URL and publishable key with `--dart-define`. Do not reuse production values.

## GitHub Actions

The Debug APK workflow on this branch is configured to build against the test project only. It is manual-only so routine pushes do not create APK builds. Run it from the Actions tab after the team is ready to build and install a test APK.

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

- Production project remains unchanged.
- No production users, profiles, listings, orders, chats, or other user-generated records were copied.
- No production database migrations or deployments are run from this branch.
- Do not merge this branch into `main` or the production implementation branch without explicit review and approval.
