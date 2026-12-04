# Archived migration drafts

Files under `supabase/archive` are historical drafts, not executable migrations. Supabase CLI does not apply them. Do not move these files back into `supabase/migrations` without a fresh review.

The delivery actor-identity drafts were replaced by a narrower MAIN-compatible migration because their original version required a bundle RPC that does not exist in MAIN and performed broad SECURITY DEFINER function grants.
