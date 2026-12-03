# Kenza email OTP configuration

The Flutter signup flow uses Supabase Auth email confirmation:
- `signUp(email, password)`
- `verifyOTP(type: OtpType.signup, email, token)`
- `resend(type: OtpType.signup, email)`

The app expects a six-digit code. Supabase decides whether the confirmation email contains a code or a clickable URL; the hosted project's **Confirm signup** template must therefore contain `{{ .Token }}`, not only `{{ .ConfirmationURL }}`.

## Hosted TEST project

Project ref: `zmsqdmctgmquxfnyzzvl`

1. Open the [TEST project's Auth Email Templates](https://supabase.com/dashboard/project/zmsqdmctgmquxfnyzzvl/auth/templates).
2. Open **Confirm signup**.
3. Set the subject to `Your Kenza verification code`.
4. Replace the template body with the content of [confirmation.html](../supabase/templates/confirmation.html).
5. Save.
6. Keep **Confirm email** enabled under Authentication → Sign In / Providers → Email.
7. Test with a brand-new email address: signup must send a six-digit code, and entering it in the app must verify the account and create a session.

## Hosted MAIN project

Project ref: `mxdcfewkajwvtwtjoeia`

Do not change MAIN while testing the TEST build. After TEST has passed, apply the same **Confirm signup** template to [MAIN Auth Email Templates](https://supabase.com/dashboard/project/mxdcfewkajwvtwtjoeia/auth/templates) before releasing a production APK.

## Magic Link / OTP template

If Kenza later adds passwordless email sign-in using `signInWithOtp`, also use [magic_link.html](../supabase/templates/magic_link.html) in the **Magic link** template. The current password-based login and signup-confirmation flow do not use this template.

## Local Supabase

The matching `content_path` settings are tracked in `supabase/config.toml`. These local template files do not automatically update an already-hosted Supabase project; hosted projects must be updated in their Dashboard as described above.
