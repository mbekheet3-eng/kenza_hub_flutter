# Kenza checkout — provider-neutral journey

**Status:** implementation specification on `feature/provider-neutral-checkout-journey`  
**Source of truth:** `kenza-checkout-design.pdf` (2026-12-05), payment migration SQL, T1–T13 test pack, and the buyer/seller decisions confirmed in chat.

## Confirmed business rules

### Fulfilment choices
1. **Kenza protected shipping** — online payment, optional buyer protection, shipment through Kenza.
2. **Kenza shipping — cash on delivery** — buyer pays the courier in cash; no online payment hold.
3. **Personal pickup / direct arrangement** — no in-app protection and no protection fee.

The PDF's checkout layout is one scrollable screen: fulfilment, items and bundle discount, bundle coupon, delivery/pickup details, item subtotal, bundle discount, optional protection, shipping, total, simple hold explanation, payment method, and a final confirmation button.

### Order lifecycle
- Buyer submits; seller accepts or rejects.
- Seller response window: 48 hours from order creation (existing order expiry behaviour).
- After seller acceptance, the buyer has 24 hours to pay. Items remain reserved during this payment window.
- A buyer can order one item or a bundle from one seller. A different seller creates a separate order.
- Bundle discounts/coupons are borne by the seller and deducted from seller proceeds.
- Shipping is priced by governorate and displayed before confirmation. Current pilot configuration is EGP 70 per shipment; it is not a universal long-term price.
- Payment confirmation is based on a verified provider callback/server-side verification, never the app return/deep-link page.
- Failed/cancelled payment can be retried against the same order within the 24-hour window. A late payment is recorded for refund/manual handling and must not reactivate an expired order.

### Buyer protection (user-confirmed)
- Optional, explicitly selected by the buyer; never preselected.
- Fee: 8% of the agreed item amount, displayed separately before the buyer submits.
- When selected, seller must see and explicitly acknowledge the protection warning before accepting.
- If the delivered item materially differs from the listing photos, quality, or what buyer and seller agreed, payment proceeds are held while the claim is reviewed.
- Seller bears return shipping / return costs when the claim is upheld as seller fault.
- Protection window: 48 hours from buyer confirmation of receipt.
- If no claim is opened before expiry, the amount becomes eligible for seller settlement. Eligibility is not proof that a payout transfer has occurred.

### Seller warning — required UI copy
> تنبيه مهم: هذا الطلب مشمول بحماية المشتري. إذا وصل المنتج مخالفًا للصور أو الجودة أو لما تم الاتفاق عليه بينك وبين المشتري، يحق للمشتري تقديم اعتراض خلال 48 ساعة من تأكيد الاستلام. عند ثبوت المخالفة، يتم تعليق تحويل مستحقاتك، وتتحمل أنت رسوم إرجاع المنتج أو الشحن المرتبط بإعادته. لا تتحمل المشتري هذه التكاليف. لا تقبل الطلب إلا بعد مراجعة هذه الشروط والموافقة عليها.

The app must record the seller's explicit acknowledgement (actor, timestamp, and policy version); a generic status update must not silently accept a protected order.

## Payment provider architecture

- Marketplace orders, totals, buyer protection, payment holds, claims, and seller settlement are provider-neutral.
- Provider adapters own only provider-specific intent creation, callback signature validation, event normalization, and provider status lookup.
- Initial adapters: Paymob and Kashier.
- The canonical payment row stores `provider`, generic provider intent/order/transaction identifiers, amount snapshot, method, status, and idempotency reference.
- Provider webhook events are append-only, scoped by provider, deduplicated, and processed idempotently.
- No card number, expiry, or CVV is stored or passed through Kenza servers. Card entry remains on the provider-hosted checkout.
- Never trust totals, fee values, seller IDs, or provider IDs supplied by the client. Recalculate/snapshot server-side.

## Payment methods shown in the PDF
- Bank card (hosted provider checkout).
- InstaPay.
- Electronic wallet.
- Cash on delivery.
- Installments are excluded unless a provider contract enables them.
- The PDF says card data is entered in the hosted provider page. Wallet/InstaPay flows must follow the selected provider's supported handoff/confirmation process; do not invent a UI or claim support until the provider confirms it.

## Required screen sequence
1. Checkout summary (single scrollable page).
2. Seller incoming order with item and buyer details, seller proceeds, no seller commission, and acknowledgement warning for protected orders.
3. Seller accepts/rejects.
4. Buyer receives accepted notification and a visible 24-hour payment deadline.
5. Payment method selection and provider-hosted input/approval.
6. Verified payment confirmation and “amount held” state.
7. Seller handover / shipment / pickup progress.
8. Buyer confirms receipt.
9. If protected, 48-hour claim window and issue-report action.
10. Claim review, return shipping responsibility, refund/adjustment decision, or release to settlement.
11. Seller settlement queue after protection expires without an open claim.

## Non-goals / safety boundaries
- This branch is not production deployment.
- No migration is applied to Supabase TEST or LIVE by this work.
- No LIVE keys, secrets, or provider dashboard settings are read or changed.
- Do not enable checkout until provider callback verification, migration tests, RLS review, and end-to-end sandbox tests pass.
- Existing Paymob columns/events are retained during migration for backwards compatibility; removing them requires a later audited migration.
