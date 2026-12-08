# Account deletion processing runbook

> Do not run this document as a bulk script. Process one verified request at a time after owner approval and legal review. The request endpoint only records the request, hides listings, deactivates device tokens, and attempts to block sign-in. It does not delete historical data.

## 1. Verify and contain

1. Find the row in `public.account_deletion_requests` by request ID.
2. Confirm the requester identity and set status to `processing`.
3. Confirm `public.profiles.account_status = 'deletion_requested'`.
4. Confirm the member's products are archived and device tokens are inactive.
5. Check the Edge Function response. If `sign_in_block_pending = true`, block sign-in from Supabase Auth admin before continuing.

## 2. Delete after dependency review

Subject to approved retention and dispute rules, identify and remove:
- Profile display data and the public member profile.
- Avatar objects in the `member-avatars` bucket and their profile references.\n- Product image objects belonging to the member's archived listings, after verifying the product/image ownership and that no open order, dispute, or safety review requires the images.
- Device token rows.
- Consent rows that are not required to demonstrate the user's privacy consent or marketing withdrawal.
- Chat content only after confirming it is not required as evidence for an open order, dispute, safety review, or support case.

Do not delete product/order/payment rows blindly. Check foreign keys and the order lifecycle first. Storage objects must be removed from their actual buckets; deleting a database row alone does not remove the object.

## 3. Anonymise historical transaction references

For completed or otherwise retained orders, replace the person's name and direct contact details with a non-reversible reference identifier. Keep the order relationship and financial facts needed to explain the transaction. Review both buyer and seller snapshots and any invoice/export copies.

## 4. Retain approved records

The current product brief proposes retaining order and invoice records for five years for tax/accounting purposes. This is a legal retention claim and is **not approved**. Do not rely on it until the owner obtains written legal/accounting confirmation of the applicable records, start date, retention period, and lawful basis.

## 5. Complete and verify

- Confirm public profile and listings are no longer visible.
- Confirm sign-in is blocked.
- Confirm storage objects and eligible personal data have been removed.
- Confirm retained transaction records are minimised and anonymised as approved.
- Set `processed_at = now()`, status = `completed`, and record the operator and outcome in the approved operational record.
- Keep only the deletion-request evidence that has an approved retention basis.
