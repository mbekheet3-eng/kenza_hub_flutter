-- PostgREST upsert (merge-duplicates) generates
-- INSERT ... ON CONFLICT (id) DO UPDATE SET id = excluded.id, gender = excluded.gender
-- which requires column-level UPDATE on id as well as gender.
-- authenticated already had UPDATE(gender/display_name/avatar_url) but not
-- UPDATE(id), so gender onboarding failed with 42501 permission denied.
-- RLS policies already restrict insert/update to the member's own row
-- (id = auth.uid() in both USING and WITH CHECK), so this narrow column
-- grant cannot be used to touch another member's profile or to move a
-- profile to a different id.
grant update (id) on public.profiles to authenticated;
