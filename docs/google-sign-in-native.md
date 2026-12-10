# Native Google sign-in setup

Google sign-in runs inside the app with the system account picker
(`google_sign_in` + Supabase `signInWithIdToken`). No browser tab opens and
the Supabase project domain is never shown to the user.

## One-time console setup (required before it works on a device)

1. **Firebase / Google Cloud (project `kenza-hub`)**
   - The Web OAuth client ID already exists and is the app default
     (`GOOGLE_WEB_CLIENT_ID` dart-define can override it for TEST).
   - Add the Android app's SHA-1 (and SHA-256) signing fingerprints for
     `com.kenza.hub` in Firebase project settings, for both the release
     keystore and the debug/test keystore. This creates the Android OAuth
     client that native sign-in requires. Download the refreshed
     `google-services.json` afterwards.
   - For the TEST package `com.kenza.hub.test`, register it the same way
     (same Google project is fine) with the test keystore SHA-1.
2. **Supabase (TEST and PROD projects)**
   - Authentication → Providers → Google: keep the provider enabled and add
     the Web client ID to **Authorized Client IDs**.
   - Enable **Skip nonce check** (needed for iOS native sign-in later).
3. **iOS (when the iOS build ships)**
   - Create an iOS OAuth client for `com.kenza.hub`, add its reversed client
     ID URL scheme to `Info.plist`, and pass it as `clientId` in
     `GoogleSignIn.initialize`.

Apple sign-in still uses the browser OAuth flow; switching it to native
(`sign_in_with_apple` + `signInWithIdToken`) is a separate step once the
Apple Developer account is active.
