# Checkout implementation status

Branch: `integration/checkout-real-main-20261207`

## TEST environment deployment — 2026-12-07

Project: `kenza-hub-test` only. No LIVE resources were changed.

- Applied `20261207215703_provider_neutral_checkout_lifecycle.sql`; Supabase recorded migration version `20261207215703`.
- Applied `20261207220301_enforce_checkout_fulfillment_payment.sql`; Supabase recorded migration version `20261207220301`.
- Applied `20261207221014_secure_order_payment_summary.sql`; Supabase recorded migration version `20261207221014`.
- Applied `20261207221014_secure_order_payment_summary.sql`; Supabase recorded migration version `20261207221014`.
- Verified the new checkout columns on `product_orders` and provider-neutral columns on `payments`.
- Verified RLS is enabled on `product_orders`, `payments`, `payment_webhook_events`, `buyer_protection_claims`, and `seller_settlements`.
- Deployed `create-delivery-order` v27, `paymob-checkout` v15, and `paymob-webhook` v12.
- `create-delivery-order` defaults a missing payment method to card for compatibility with the existing app.
- Added and verified database guards: online orders cannot be marked delivered before payment is confirmed, and COD orders cannot be completed before courier cash collection.
- Cash-on-delivery orders cannot select buyer protection until the unresolved policy is approved.

## Flutter implementation in this branch

- Adds a real, scrollable `CheckoutScreen` and routes Product Details > Buy to it after login and pending-offer validation.
- The screen submits a real order request through `MarketplaceTransactionService` and the TEST Edge Function/RPC; it is not an in-memory preview.
- Adds personal pickup, Kenza shipping, optional 8% protection for online payment, and COD without protection.
- Existing Orders & Offers screen reads real order/payment state and contains seller actions, payment initiation, buyer protection claim entry, a ticking 24-hour payment countdown, and fulfillment gates.
- Only the deployed Paymob card TEST provider is currently exposed in the payment action; Kashier, wallet, and InstaPay are not presented as available.
- Hosted card checkout remains provider-hosted; Kenza does not collect card details.

## Not complete / not yet verified end-to-end

- SQL assertions passed on TEST for the two fulfillment guards, and existing order rows remained unchanged.
- Removed the critical SECURITY DEFINER payment-summary view warning by switching to a SECURITY INVOKER view with participant-only RLS and column-level grants. Buyer/unrelated-user access assertions passed; provider transaction IDs remain unreadable to authenticated clients.
- Supabase's critical security issue count is now zero. Existing warnings remain: leaked-password protection is disabled, and several pre-existing SECURITY DEFINER RPCs are executable by authenticated/anon roles. Those broader auth/RPC warnings were not changed in this checkout task.
- No authenticated device session was used to create a test order after deployment.
- No Paymob Sandbox transaction or verified callback has been completed after this migration.
- Kashier functions are included in source but have not been deployed to TEST; required TEST secrets were not inspected.
- InstaPay request-to-pay/QR is not wired.
- Wasilha/courier authenticated COD collection callback is not connected. The COD collection RPC exists, but no courier integration calls it yet.
- Provider-specific refunds and seller payout transfers are not implemented; these remain staff/provider handling.
- Bundle cart, bundle discount, and coupon checkout are not connected to this single-product screen.
- Shipping is currently the EGP 70 TEST pilot snapshot, not the final governorate-based rate table.
- The PDF leaves the 8% protection fee on COD unresolved. The current implementation does not add it or allow opting into it for COD.
- 48-hour protection begins only after the backend records buyer receipt. A scheduled expiry job is installed only if `pg_cron` is available.

## Verification

- Source branch `feature/provider-neutral-checkout-journey` passed Flutter analyze, Flutter tests, Deno checks, and SQL syntax parsing in GitHub Actions runs #11 and #12 on commit `07b1808`.
- The new full-screen checkout and its Product Details routing were added after those runs. This main-based integration PR must pass its own CI before it is considered verified.
- No LIVE deployment and no merge to `main` have been performed.

- The PR workflow also builds a TEST-only debug APK with the TEST Supabase URL/key and `KENZA_CHECKOUT_TEST_MODE=true`; the artifact is published by GitHub Actions when that job succeeds.
