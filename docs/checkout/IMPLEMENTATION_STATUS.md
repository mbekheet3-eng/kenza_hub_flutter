# Checkout implementation status

Branch: `feature/provider-neutral-checkout-journey`

## Added on this branch

- Provider-neutral payment identifiers and webhook ledger migration candidate.
- Order snapshots for fulfilment method, optional buyer protection, 8% protection fee, shipping fee, payment method, 24-hour online-payment deadline, and 48-hour post-receipt protection deadline.
- Kenza shipping order creation passes the buyer's protection and payment choices to a server-side RPC; amount snapshots are calculated server-side.
- Personal pickup order path stores a private seller pickup-address snapshot on the order. The address is not fetched before the buyer submits the request.
- Seller acceptance for a protected order goes through an explicit acknowledgement RPC and a warning dialog.
- Buyer claim submission is available during the 48-hour active protection window.
- Claim creation moves the order to disputed and freezes the settlement ledger.
- Claim resolution can mark a seller-fault case for refund review or release a rejected claim's settlement.
- Settlement eligibility is separated from actual transfer. Expired protection windows are processed by a scheduled function when pg_cron is available.
- Paymob checkout/webhook writes the generic provider fields while retaining legacy Paymob fields.
- Kashier TEST hosted checkout and HMAC-SHA256 webhook verification are added.
- CI workflow runs Flutter analyze/tests and Deno type checks on this branch.

## Not complete / blocked on external integration or further implementation

- **No migration has been applied** to Supabase TEST or LIVE. The migration is a candidate and still needs database-level review and execution against a disposable PostgreSQL fixture.
- Kashier cannot be sandbox-tested until the TEST Payment API Key and Secret Key are created and saved as Supabase TEST secrets. Do not paste them into Git or chat.
- Kashier hosted checkout currently offers card and wallet. InstaPay uses a separate direct-API QR/request-to-pay flow and is not wired into the app yet.
- COD collection is modeled, but the Wasilha/courier authenticated collection callback is not connected. Until that exists, a COD payment cannot safely become collected/paid.
- Refunds are marked `refund_required` for staff/provider handling; provider-specific refund execution and reconciliation are not yet wired.
- Seller settlements are queued as `eligible`; automatic payout transfers are not implemented. A payout provider, seller payout details, and transfer reconciliation are required.
- Bundle cart/discount/coupon checkout is not yet connected to this single-product checkout path.
- Shipping is currently the EGP 70 pilot snapshot; the governorate-based shipping-rate table/calculation is not implemented in this branch.
- No production deployment, LIVE secrets, or LIVE database changes have been made.

## Required verification before TEST deployment

1. Both CI jobs pass.
2. Run the candidate migration against a disposable PostgreSQL fixture based on the real current schema.
3. Verify RLS, grants, trigger order, and the new security-definer RPCs.
4. Run Paymob and Kashier TEST end-to-end: success, failure, duplicate webhook, amount mismatch, late success, and retry.
5. Run protected order lifecycle: seller acknowledgement, buyer receipt, claim before 48 hours, rejected claim, upheld claim, and settlement eligibility after expiry.
6. Run COD collection and personal pickup tests.
7. Only then consider deploying to Supabase TEST with explicit approval. LIVE remains out of scope.
