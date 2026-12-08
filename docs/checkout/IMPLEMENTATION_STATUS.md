# Checkout implementation status

Branch: `integration/checkout-real-main-20261207`

## TEST environment deployment — 2026-12-07

Project: `kenza-hub-test` only. No LIVE resources were changed.

- Applied `20261207215703_provider_neutral_checkout_lifecycle.sql`; Supabase recorded migration version `20261207215703`.
- Applied `20261207220301_enforce_checkout_fulfillment_payment.sql`; Supabase recorded migration version `20261207220301`.
- Applied `20261207221014_secure_order_payment_summary.sql`; Supabase recorded migration version `20261207221014`.
- Verified the new checkout columns on `product_orders` and provider-neutral columns on `payments`.
- Verified RLS is enabled on `product_orders`, `payments`, `payment_webhook_events`, `buyer_protection_claims`, and `seller_settlements`.
- Deployed `create-delivery-order` v27, `paymob-checkout` v15, and `paymob-webhook` v12.
- `create-delivery-order` defaults a missing payment method to card for compatibility with existing app builds.
- Database guards were tested: unpaid online orders cannot be marked delivered, and COD orders cannot be completed before courier cash collection.
- The 48-hour protection expiry job is active in `pg_cron`.

## Flutter implementation in this branch

- Adds a real, scrollable `CheckoutScreen` and routes Product Details > Buy to it after login and pending-offer validation.
- The screen submits a real order request through `MarketplaceTransactionService` and the TEST Edge Function/RPC; it is not an in-memory preview.
- Adds personal pickup, Kenza shipping, optional 8% protection for online payment, and COD without protection while the COD policy remains unresolved.
- Orders & Offers reads real order/payment state and contains seller accept/reject and fulfilment actions, a ticking 24-hour payment countdown, Paymob hosted payment initiation, and buyer protection claim entry.
- The deployed Paymob card TEST provider is the only payment provider exposed in the UI. Kashier source is included but not deployed; wallet and InstaPay are not presented as available.
- Hosted card checkout opens in the in-app browser. Kenza does not collect or store card details.
- Production launch flags keep payment and buyer-protection features off by default; the TEST APK build explicitly enables `KENZA_CHECKOUT_TEST_MODE=true`.

## Security hardening

- Replaced the critical SECURITY DEFINER `order_payment_summary` view with a SECURITY INVOKER view, participant-only RLS, and column-level grants.
- Buyer/unrelated-user access assertions passed; authenticated clients cannot read provider transaction IDs.
- Supabase's critical security issue count is now zero. Existing warnings remain: leaked-password protection is disabled, and several pre-existing SECURITY DEFINER RPCs are executable by authenticated/anon roles. Those broader auth/RPC warnings were not changed in this checkout task.

## Not complete / not yet verified end-to-end

- No authenticated device session has created a test order after deployment.
- No Paymob Sandbox transaction or verified callback has been completed after this migration.
- Kashier functions have not been deployed to TEST; required TEST secrets were not inspected.
- InstaPay request-to-pay/QR is not wired.
- Wasilha/courier authenticated COD collection callback is not connected. The COD collection RPC exists, but no courier integration calls it yet.
- Provider-specific refunds and seller payout transfers are not implemented; these remain staff/provider handling.
- Bundle cart, bundle discount, and coupon checkout are not connected to this single-product screen.
- Shipping is currently the EGP 70 TEST pilot snapshot, not the final governorate-based rate table.
- The PDF leaves the 8% protection fee on COD unresolved. The current implementation does not add it or allow opting into it for COD.

## Verification

- On the tested integration revision, Flutter analyze, Flutter tests, Deno type-check, and SQL syntax parsing passed.
- A TEST-only debug APK build is configured in the PR workflow; the artifact is published by GitHub Actions only if that build succeeds.
- The latest widget-test import correction and final security migration are being validated by the newest GitHub Actions run.
- No LIVE deployment and no merge to `main` have been performed.
