# TEST-only migration archive

Files under this directory are preserved for historical/test-environment reference only.

- Supabase CLI does **not** apply files from this directory as migrations.
- Never copy these files back into `supabase/migrations` or run them against MAIN.
- The bundle-order migrations were explicitly approved for the isolated TEST project only; bundle tables are not present in MAIN and the bundle feature flag remains disabled by default.
- `20261130210252_test_safe_push_dispatch.sql` hardcodes the TEST Supabase Edge Function URL. It must never be applied to MAIN.
- `20261129110000_add_product_details_fields.sql` was marked TEST-only even though MAIN records the equivalent deployed schema under migration version `20261130001622`; a reconstructed source matching that MAIN ledger version is maintained separately in `supabase/migrations`.

Promotion of any archived feature requires a new review, a new production migration version, and explicit approval before applying to MAIN.
