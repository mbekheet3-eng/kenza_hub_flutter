# Kashier TEST adapter

## Required Supabase TEST secrets

- `KASHIER_MID` — merchant ID (for this account: `MID-55254-170`)
- `KASHIER_API_KEY` — Payment API Key; used to verify webhook HMAC signatures
- `KASHIER_SECRET_KEY` — Secret Key; sent raw in the Authorization header to Kashier

Never put any of these values in Flutter, Git, an issue, or this document. The TEST keys and LIVE keys are separate.

## Endpoints

- Create hosted payment session: `POST https://test-api.kashier.io/v3/payment/sessions`
- Hosted payment page: the returned `sessionUrl` on `https://payments.kashier.io`
- Kenza webhook: `/functions/v1/kashier-webhook`

The checkout adapter calculates the amount from the order snapshot in Supabase; it does not accept a client-supplied amount. It records the session ID and merchant order reference in generic provider columns.

## Webhook verification

Kashier transaction webhooks are verified using `x-kashier-signature`, HMAC-SHA256, and the Payment API Key (not the Secret Key). The adapter:
1. Reads `data.signatureKeys`, sorts the field names alphabetically as the transaction-webhook guide specifies, and URL-encodes each value using RFC3986 encoding.
2. Rebuilds the key/value payload and computes HMAC-SHA256.
3. Requires signed amount, currency, Kashier session ID, merchant order ID, status, and transaction ID.
4. Checks EGP amount and merchant order reference against the stored payment before changing any order.
5. Deduplicates by provider + transaction ID + status + event.
6. Never treats a browser redirect as proof of payment.

A successful but late payment is marked `refund_required` and sent to review; it does not revive an expired order.

## Current implementation boundary

The hosted checkout is TEST-only. It offers card and wallet through Kashier's hosted UI. InstaPay is not forced into the request until the exact method identifier and availability for this merchant are confirmed. COD is tracked separately and must be confirmed by the authenticated courier/Wasilha collection callback before settlement.

No LIVE keys, dashboard settings, or production endpoints are used.
