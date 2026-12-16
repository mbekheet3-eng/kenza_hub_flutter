# Cloudflare Turnstile on the auth screens

Status: client integration only. CAPTCHA protection is **not** enabled
in Supabase yet, and nothing here changes that. Enabling it is a
separate, deliberate step (see "Activation order" — doing it in the
wrong order locks out every already-installed build).

## What is wired

- `lib/widgets/turnstile_challenge.dart` renders Cloudflare's managed
  challenge in the official `webview_flutter` WebView, loading
  `challenges.cloudflare.com/turnstile/v0/api.js` with explicit render.
  No unofficial Turnstile package is used.
- The page origin presented to Cloudflare is `https://kenzahub.com/`
  (local HTML, that base URL; nothing is fetched from the site). The
  Turnstile widget in the Cloudflare dashboard must allowlist the
  hostname `kenzahub.com`, or Cloudflare refuses tokens (110200).
- Screens: email-OTP entry (`SignupScreen`), password login + forgot
  password + signup-code resend (`LoginScreen`), and code resend
  (`EmailOtpScreen`). Each sends the token as `captchaToken` and
  resets the challenge after every attempt — Turnstile tokens are
  single-use and live five minutes.
- Supabase gates `/signup`, `/otp`, `/recover`, `/resend` and the
  password grant of `/token`. It does **not** gate OTP verification,
  and it exempts the `id_token` grant, so native Google sign-in needs
  no token and is deliberately left untouched.
- The secret key never enters the app or this repo. It belongs only in
  Supabase → Authentication → Bot and Abuse Protection.

## Site key

The public site key is a build-time define, empty by default:

```
--dart-define=TURNSTILE_SITE_KEY=0x...
```

With no define the challenge renders nothing, no token is sent, and
sign-in behaves exactly as before Turnstile. If the challenge fails
to load or stalls (20 s), the screen shows a clear retry row and
still lets the user submit without a token (fail-open): correct while
Supabase CAPTCHA is off, and once it is on Supabase answers
`captcha_failed`, which the app maps to a clear Arabic/English/French
message instead of a raw error.

## Activation order (important)

Supabase CAPTCHA is a project-wide switch with no client-version
awareness. The moment it is enabled, any installed build that sends
no token fails email sign-in with
`captcha protection: request disallowed (no captcha_token found)`.

1. Create the Turnstile widget in Cloudflare (hostname
   `kenzahub.com`, managed mode). Keep the secret key out of the repo.
2. Ship a build carrying `--dart-define=TURNSTILE_SITE_KEY=...` and
   verify on a real device that the challenge solves and email OTP,
   password login, forgot password and resend all work (tokens are
   sent but not yet enforced).
3. Only then enable CAPTCHA protection in Supabase (provider:
   Turnstile, paste the secret key), first on TEST, verify the full
   flow there, then on PROD.
4. Accept that builds older than step 2 lose email sign-in at step 3
   (Google sign-in keeps working). Time step 3 with a forced-update
   or a natural update cycle if that matters.
