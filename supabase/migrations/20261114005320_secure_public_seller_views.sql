
-- Make the public review view respect caller permissions and expose only safe columns.
drop view public.seller_public_reviews;
drop view public.seller_review_summaries;

create policy "Public can read published seller reviews"
on public.seller_reviews for select to anon, authenticated
using (status = 'published');

revoke all on public.seller_reviews from anon, authenticated;
grant select (id, seller_id, rating, comment, status, created_at) on public.seller_reviews to anon, authenticated;
grant insert on public.seller_reviews to authenticated;
grant update (status) on public.seller_reviews to authenticated;

create view public.seller_public_reviews
with (security_invoker = true, security_barrier = true)
as
select id, seller_id, rating, comment, created_at
from public.seller_reviews
where status = 'published';

create view public.seller_review_summaries
with (security_invoker = true, security_barrier = true)
as
select seller_id,
       round(avg(rating)::numeric, 2) as average_rating,
       count(*)::bigint as review_count
from public.seller_reviews
where status = 'published'
group by seller_id;

grant select on public.seller_public_reviews to anon, authenticated;
grant select on public.seller_review_summaries to anon, authenticated;

-- Expose only verified verification types; do not expose Auth user records or phone numbers.
drop view public.seller_public_badges;

create policy "Public can read verified seller badges"
on public.seller_verifications for select to anon, authenticated
using (status = 'verified');

revoke all on public.seller_verifications from anon, authenticated;
grant select (id, seller_id, verification_type, status, submitted_at, reviewed_at, updated_at)
  on public.seller_verifications to authenticated;
grant select (seller_id, verification_type, status, reviewed_at)
  on public.seller_verifications to anon;
grant insert on public.seller_verifications to authenticated;
grant update (status, reviewed_at, reviewed_by, updated_at) on public.seller_verifications to authenticated;

create view public.seller_public_badges
with (security_invoker = true, security_barrier = true)
as
select seller_id, verification_type as badge_type, reviewed_at as verified_at
from public.seller_verifications
where status = 'verified';

grant select on public.seller_public_badges to anon, authenticated;
