
create table public.product_orders (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete restrict,
  buyer_id uuid not null references auth.users(id) on delete restrict,
  seller_id uuid not null references auth.users(id) on delete restrict,
  agreed_price numeric(12,2) not null check (agreed_price > 0),
  currency text not null default 'EGP' check (currency ~ '^[A-Z]{3}$'),
  status text not null default 'pending' check (status in ('pending','accepted','rejected','cancelled','completed')),
  buyer_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint product_orders_distinct_parties check (buyer_id <> seller_id)
);

create index product_orders_buyer_created_idx on public.product_orders (buyer_id, created_at desc);
create index product_orders_seller_created_idx on public.product_orders (seller_id, created_at desc);

create table public.product_offers (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete restrict,
  buyer_id uuid not null references auth.users(id) on delete restrict,
  seller_id uuid not null references auth.users(id) on delete restrict,
  offered_price numeric(12,2) not null check (offered_price > 0),
  currency text not null default 'EGP' check (currency ~ '^[A-Z]{3}$'),
  status text not null default 'pending' check (status in ('pending','accepted','rejected','withdrawn','expired')),
  message text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint product_offers_distinct_parties check (buyer_id <> seller_id)
);

create index product_offers_buyer_created_idx on public.product_offers (buyer_id, created_at desc);
create index product_offers_seller_created_idx on public.product_offers (seller_id, created_at desc);

create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete restrict,
  buyer_id uuid not null references auth.users(id) on delete restrict,
  seller_id uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  last_message_at timestamptz not null default now(),
  constraint conversations_distinct_parties check (buyer_id <> seller_id),
  constraint conversations_unique_product_pair unique (product_id, buyer_id, seller_id)
);

create index conversations_buyer_last_message_idx on public.conversations (buyer_id, last_message_at desc);
create index conversations_seller_last_message_idx on public.conversations (seller_id, last_message_at desc);

create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete restrict,
  sender_id uuid not null references auth.users(id) on delete restrict,
  body text not null check (length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index messages_conversation_created_idx on public.messages (conversation_id, created_at asc);

alter table public.product_orders enable row level security;
alter table public.product_offers enable row level security;
alter table public.conversations enable row level security;
alter table public.messages enable row level security;

create policy "Order participants can read their orders"
on public.product_orders for select to authenticated
using ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id);

create policy "Buyers can create orders for published products"
on public.product_orders for insert to authenticated
with check (
  (select auth.uid()) = buyer_id
  and buyer_id <> seller_id
  and exists (
    select 1 from public.products p
    where p.id = product_id and p.owner_id = seller_id and p.status = 'published'
  )
);

create policy "Order participants can update status"
on public.product_orders for update to authenticated
using ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id)
with check ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id);

create policy "Offer participants can read their offers"
on public.product_offers for select to authenticated
using ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id);

create policy "Buyers can create offers for published products"
on public.product_offers for insert to authenticated
with check (
  (select auth.uid()) = buyer_id
  and buyer_id <> seller_id
  and exists (
    select 1 from public.products p
    where p.id = product_id and p.owner_id = seller_id and p.status = 'published'
  )
);

create policy "Offer participants can update offers"
on public.product_offers for update to authenticated
using ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id)
with check ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id);

create policy "Conversation participants can read conversations"
on public.conversations for select to authenticated
using ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id);

create policy "Buyer can start conversation with product seller"
on public.conversations for insert to authenticated
with check (
  (select auth.uid()) = buyer_id
  and buyer_id <> seller_id
  and exists (
    select 1 from public.products p
    where p.id = product_id and p.owner_id = seller_id and p.status = 'published'
  )
);

create policy "Conversation participants can read messages"
on public.messages for select to authenticated
using (
  exists (
    select 1 from public.conversations c
    where c.id = conversation_id
      and ((select auth.uid()) = c.buyer_id or (select auth.uid()) = c.seller_id)
  )
);

create policy "Participants can send messages as themselves"
on public.messages for insert to authenticated
with check (
  (select auth.uid()) = sender_id
  and exists (
    select 1 from public.conversations c
    where c.id = conversation_id
      and ((select auth.uid()) = c.buyer_id or (select auth.uid()) = c.seller_id)
  )
);

grant select, insert on public.product_orders to authenticated;
grant update (status, updated_at) on public.product_orders to authenticated;
grant select, insert on public.product_offers to authenticated;
grant update (status, updated_at) on public.product_offers to authenticated;
grant select, insert on public.conversations to authenticated;
grant select, insert on public.messages to authenticated;

revoke all on public.product_orders, public.product_offers, public.conversations, public.messages from anon;
