# Payment gateway selection

The app always calls the `payment-checkout` Edge Function. The gateway is
chosen server-side with the `PAYMENT_GATEWAY` secret:

- `kashier` (default when unset)
- `paymob`

Any other value fails closed. Switching gateways needs no app rebuild:
change the secret in Supabase Edge Functions secrets for that project.

Current trial setup: TEST uses `paymob` with `PAYMOB_ENVIRONMENT=test`
(test integration `6084713`); PROD stays on `kashier`.
