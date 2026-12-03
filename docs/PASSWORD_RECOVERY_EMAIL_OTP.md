# Password recovery with email OTP

Kenza's forgot-password flow now expects a six-digit recovery code instead of a reset link.

## Required Supabase Dashboard change

The Reset Password email template is hosted in Supabase and is not changed by Flutter/GitHub commits.

In the Kenza Supabase project, open **Authentication → Email Templates → Reset Password** and set:

- **Subject:** `كود استعادة كلمة المرور في كنزا | Kenza Password Recovery Code`
- **Body:** replace the link-based body with the HTML below.

```html
<div style="font-family:Arial,sans-serif;max-width:520px;margin:0 auto;padding:24px;color:#222">
  <h2 style="margin:0 0 16px">استعادة كلمة المرور في كنزا</h2>
  <p style="margin:0 0 18px">استخدم الكود التالي لاستعادة كلمة المرور. إذا لم تطلب ذلك، يمكنك تجاهل هذه الرسالة.</p>
  <div style="font-size:34px;font-weight:700;letter-spacing:10px;text-align:center;padding:18px 12px;margin:18px 0;background:#f3f4f6;border-radius:12px;color:#111">
    {{ .Token }}
  </div>
  <p style="margin:0 0 8px">أدخل الكود داخل تطبيق كنزا لإكمال العملية.</p>
  <p style="margin:0;color:#666;font-size:13px">Kenza — Password Recovery</p>
</div>
```

Important:
- Keep `{{ .Token }}` exactly as written. Do not replace it with `{{ .ConfirmationURL }}` or `{{ .TokenHash }}`.
- Do not add spaces inside the token variable.
- Save the template before testing.
- The code is verified by the app with Supabase `OtpType.recovery`; after verification, the user chooses and saves a new password.
- Keep Supabase email SMTP configured and test using a test account before releasing a new APK.

## End-to-end test

1. On the login screen, enter the email of a test account and tap **Forgot password?**
2. Confirm that the app opens the six-digit code screen.
3. Confirm that the Reset Password email contains a code, not a reset link.
4. Enter the code and verify that the app opens the new-password screen.
5. Save a new password and confirm that the user can sign in with it.
6. Request another code and confirm that resend works; confirm an incorrect or expired code is rejected.
