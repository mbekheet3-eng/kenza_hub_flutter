-- ============================================================================
-- Paymob integration — Migration 1: payment tables + safe views (MAIN candidate)
-- v2.3 candidate (reviewed 2026-12-03; derived from the preserved v2.2 source).
-- Intended repo path:
--   supabase/migrations/20261204150000_create_paymob_payments.sql
--
-- STATUS: CANDIDATE ONLY. NOT APPLIED TO MAIN OR PROD.
-- This review did not access a TEST Supabase project. MAIN has no Paymob
-- tables/views/payment columns and has no Paymob migration recorded yet.
-- The original v2.2 SQL reference is preserved under docs/paymob/ as history.
--
-- IMPORTANT MAIN DEPLOYMENT GATE (read-only audit 2026-12-04, after PR #55):
-- the repository has 98 executable migration files and MAIN has 94 ledger
-- records. Four existing repository versions remain pending; there are no
-- remaining DB-only ledger versions without source files. The latest MAIN
-- ledger version is 20261204113650 and the latest executable repository
-- migration version is 20261204120000. This candidate uses the next reviewed
-- unique version 20261204150000 and would become the fifth pending migration
-- if merged. Review the pending migration order before any deployment; do not
-- run supabase db push or apply this candidate to MAIN without separate
-- explicit production approval.
--
-- Scope: creates payments + webhook-event tables and two views, and adds
-- payment-related columns to the existing public.product_orders table.
-- It also installs table triggers, constraints, indexes, grants and view
-- security settings. Phase 1 only: cards, single orders, 8% buyer
-- protection fee on agreed price, immediate Capture. No bundles, wallets,
-- or Auth/Capture.
--
-- Depends on: existing public.product_orders schema and its current
-- buyer_id, seller_id, agreed_price and order lifecycle columns.
--
-- Changes in v2 (the 8 review points, nothing else):
--   (1) payments_creation_ids_check: 'confirmed' means all three Paymob
--       ids are present; any other creation_state means all three are
--       NULL (v1 allowed partial ids in non-confirmed states).
--   (2) Piaster amount columns are bigint, not integer
--       (product_price_cents, fee_cents, delivery_fee_cents,
--       amount_cents). fee_percent stays integer (it is a percent).
--   (3) order_payment_summary: security_barrier=true, owner pinned
--       explicitly to postgres, plus real isolation tests for
--       buyer / seller / third party (tests T-M1-A..T-M1-H, supplied
--       separately in the TEST-only v2.4 test pack).
--   (4) Webhook log: raw data is immutable (trigger blocks UPDATE of
--       raw columns and any DELETE); processing_outcome records the
--       outcome of each event; the phase-2 RPC sets processed_at +
--       outcome in the same transaction as the payment update.
--   (5) Dedup description corrected: without event_id, the
--       (transaction, kind, payload_hash) key catches exact
--       re-deliveries only — it CANNOT distinguish two independent
--       events with identical payloads; a colliding second event
--       must go to manual review, never be silently dropped.
--   (6) Consistency constraints between payment status and paid_at /
--       Paymob transaction id. void_required is NOT a capture:
--       paid_at stays NULL for it.
--   (7) payment_attempts_needing_review: SELECT granted explicitly
--       to service_role (and to nobody else); comment corrected.
--   (8) Re-run safety made real (see below) — the v1 "Idempotent"
--       claim was not true for constraints and column types.
--
-- Historical changes in v2.1 (review corrections, 2026-12-02; the v2.1
-- draft was never applied or delivered, and changes superseded by v2.3
-- are identified below):
--   (a) v2.1 originally used DROP VIEW + CREATE VIEW. v2.3 below replaces
--       that with CREATE OR REPLACE + ALTER VIEW SET to avoid dependency
--       failures while still explicitly setting security options.
--   (b) payment_attempts_needing_review: owner pinned explicitly to
--       postgres (ALTER VIEW) and security_barrier = true, like
--       order_payment_summary — the v2 draft relied on "the migration
--       runs as postgres" for this view.
--   (c) v2.1 originally granted only SELECT + INSERT to service_role.
--       v2.3 adds column-level UPDATE only for processing metadata, matching
--       the grants verified on the live TEST project.
--   (d) Fallback dedup index is NO LONGER UNIQUE (fix 5, corrected):
--       a unique (transaction, kind, payload_hash) index makes a
--       colliding second independent event unrecordable (its INSERT
--       fails with 23505), which contradicts "never silently dropped".
--       Dedup is enforced by the phase-2 RPC (advisory lock + lookup +
--       outcome marking); the index is now a lookup index only. The
--       event_id unique index stays (a repeated event_id IS the same
--       event, so rejecting it loses nothing).
--   (e) REVOKE EXECUTE on set_payments_updated_at() (trigger function,
--       same repo precedent as the webhook trigger function below).
--
-- Changes in v2.2 (corrections after محمد's review of the v2 delivery
-- and its test pack — the 8 points stay closed, these are the 6 fixes
-- only):
--   (1) delivery_fee_cents is now ENFORCED to 0 in Phase 1
--       (payments_delivery_fee_phase1_check): the Paymob amount is
--       price + 8% only, and shipping collection is undecided, so a
--       non-zero delivery fee would charge the buyer an amount that was
--       never approved. A default of 0 alone relies on every writer
--       remembering to pass 0; the CHECK makes it a rule. When shipping
--       is priced, a new migration relaxes it (the amount formula
--       already includes delivery_fee_cents).
--   (2) service_role gets an explicit GRANT on payments: SELECT,
--       INSERT, UPDATE — no DELETE (history is never deleted). The
--       SECURITY DEFINER RPCs run as postgres and do not need it; the
--       grant exists so server-side access does not rely on Supabase's
--       default service_role privileges.
--   (3) Re-run safety scope clarified (see below): the file supports
--       a fresh apply, a re-run of v2/v2.1/v2.2, AND convergence from
--       an applied v1 (§1b/§2b) — with the stated data-validation
--       caveat. v1 was never applied to any database, so the
--       convergence path is defensive.
--   (4) Tests fixed (supplied separately in the TEST-only v2.4 pack):
--       T3 uses a separate order per pending attempt (the partial
--       unique index forbids two pending attempts on one order);
--       T7a/T7b split into a permissions test (service_role, 42501)
--       and a trigger test (postgres, 55000); T10 and T-M1-H use a
--       separate order per active attempt; T-M1-E parentheses fixed.
--
-- Changes in v2.3 (main-readiness corrections, 2026-12-03):
--   (1) Header now accurately describes the ALTER TABLE on product_orders
--       and distinguishes the TEST-applied shortened migration from this
--       candidate.
--   (2) service_role privileges are deterministic: payments is explicitly
--       reset then granted SELECT/INSERT/UPDATE (never DELETE); webhook
--       events is explicitly reset then granted SELECT/INSERT plus
--       column-level UPDATE ONLY on processing_outcome and processed_at.
--       This matches the live TEST grant shape verified by
--       has_column_privilege(). Raw event columns and DELETE remain blocked.
--   (3) Views use CREATE OR REPLACE + ALTER VIEW options instead of DROP,
--       preserving dependent objects. Existing owner and grants are reset.
--   (4) product_orders payment_status CHECK is explicitly converged, and
--       authenticated users are explicitly denied writes to the five
--       server-managed payment/review columns.
--   (5) Re-run claims are narrowed: T12 is catalog inspection, not a
--       migration re-run test. This migration is intended to be applied
--       once through the migration ledger; manual re-runs are not a
--       substitute for migration-history reconciliation.
--
-- Re-run / convergence notes:
--   * This migration is designed for one ordered application through the
--     Supabase migration ledger. Do not manually replay it on a live DB.
--   * The CREATE TABLE IF NOT EXISTS statements do not repair arbitrary
--     partially-created tables. Explicit ALTER/constraint sections below
--     converge the known v1/v2 payment-table differences only.
--   * Views use CREATE OR REPLACE and ALTER VIEW, avoiding DROP VIEW
--     dependency failures. Their existing output columns must remain
--     compatible with this definition.
--   * Adding/replacing CHECK constraints validates existing rows and fails
--     loudly if data violates the intended Phase-1 rules.
--   * Test T12 inspects the applied catalog; it does NOT execute this file
--     again and must not be described as a re-run test.

-- ============================================================================

-- --------------------------------------------------------------------------
-- 1) payments — one row per payment attempt (history is never deleted)
-- --------------------------------------------------------------------------
create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.product_orders (id),
  -- Paymob identifiers. NULL until the Intention is created at Paymob:
  -- the attempt is reserved in the DB *before* the Paymob call (phase 2).
  paymob_order_id bigint,
  paymob_intention_id text,
  integration_id bigint,
  -- Idempotency key sent to Paymob as merchant_order_id. Set at reserve
  -- time to the attempt id. A retry of an 'unknown' creation reuses the
  -- SAME merchant_order_id so Paymob can dedupe / return the same
  -- Intention (whether Paymob dedupes on it is verified in phase 2).
  merchant_order_id text not null unique,
  -- Price snapshot at attempt creation (bigint piasters). Source:
  -- product_orders.agreed_price (the price fixed in the order), never
  -- the current product price. Fee is 8% half-up; delivery is 0 in
  -- phase 1 — enforced by payments_delivery_fee_phase1_check below,
  -- not just defaulted (shipping collection is undecided, pending the
  -- shipping contract). bigint: integer overflows at ~21.5M piasters,
  -- and the fee formula multiplies the price by 8 before dividing.
  product_price_cents bigint not null,
  fee_percent integer not null default 8,
  fee_cents bigint not null,
  delivery_fee_cents bigint not null default 0,
  amount_cents bigint not null,
  currency text not null default 'EGP',
  payment_method text not null default 'card',
  -- Paymob transaction id. NULL until Paymob reports a transaction.
  paymob_transaction_id bigint unique,
  status text not null default 'pending',
  -- creation_state tracks whether the Intention is known to exist at
  -- Paymob. 'unknown' = the create call failed ambiguously (timeout /
  -- dropped connection after the request was sent). A retry is BLOCKED
  -- while creation_state = 'unknown' until it is resolved (same
  -- merchant_order_id retry, Paymob dashboard check, or webhook).
  -- 'failed' = definitively not created (safe to retry).
  creation_state text not null default 'not_attempted',
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  paid_at timestamptz,

  constraint payments_status_check check (status in (
    'pending', 'authorized', 'paid', 'failed', 'expired',
    'refund_required', 'void_required', 'refunded', 'voided'
  )),
  constraint payments_creation_state_check check (creation_state in (
    'not_attempted', 'confirmed', 'failed', 'unknown'
  )),
  -- 'confirmed' means the Intention exists at Paymob: all three ids are
  -- present. Any other creation_state means NONE of the three is
  -- present: partial ids (e.g. only paymob_order_id set while
  -- 'failed') are rejected. v1's equivalence check allowed partial ids.
  constraint payments_creation_ids_check check (
    (creation_state = 'confirmed'
     and paymob_intention_id is not null
     and paymob_order_id is not null
     and integration_id is not null)
    or
    (creation_state <> 'confirmed'
     and paymob_intention_id is null
     and paymob_order_id is null
     and integration_id is null)
  ),
  -- paid_at is set exactly when money was captured: 'paid', or an
  -- attempt that was paid and now needs / has been refunded.
  -- void_required / voided are NOT captures (auth-only, voided):
  -- paid_at stays NULL for them, as for pending / authorized /
  -- failed / expired.
  -- NOTE for phase 2: the webhook/inquiry RPC must set status, paid_at
  -- and paymob_transaction_id in a SINGLE UPDATE — CHECKs are evaluated
  -- per statement, so setting them in separate statements would fail
  -- on the intermediate row.
  constraint payments_paid_at_consistency_check check (
    (status in ('paid', 'refund_required', 'refunded')
     and paid_at is not null)
    or
    (status in ('pending', 'authorized', 'failed', 'expired',
                'void_required', 'voided')
     and paid_at is null)
  ),
  -- A Paymob transaction id exists only once Paymob reports a
  -- transaction: a paid / authorized / refund_required / void_required /
  -- refunded / voided attempt always has one (the auth or capture
  -- transaction); a pending attempt never has one. failed / expired may
  -- or may not carry one (a failed transaction can exist; a creation
  -- failure has none), so no constraint is placed on them here.
  constraint payments_transaction_id_consistency_check check (
    (status in ('paid', 'authorized', 'refund_required', 'void_required',
                'refunded', 'voided')
     and paymob_transaction_id is not null)
    or
    (status = 'pending' and paymob_transaction_id is null)
    or
    (status in ('failed', 'expired'))
  ),
  constraint payments_price_positive_check check (product_price_cents > 0),
  constraint payments_amount_positive_check check (amount_cents > 0),
  -- 8% half-up, bigint division: fee = (price * 8 + 50) / 100.
  constraint payments_fee_formula_check check (
    fee_cents = (product_price_cents * 8 + 50) / 100
  ),
  constraint payments_fee_percent_check check (fee_percent = 8),
  constraint payments_amount_sum_check check (
    amount_cents = product_price_cents + fee_cents + delivery_fee_cents
  ),
  -- Phase 1 only: the delivery fee is ALWAYS 0. Shipping collection is
  -- undecided (pending the Waslha contract) and the Paymob amount is
  -- price + 8% only — a non-zero delivery fee would charge the buyer an
  -- amount that was never approved. Enforced here, not just defaulted,
  -- so no writer can set it by mistake. When shipping is priced, a new
  -- migration relaxes this constraint; the amount formula above already
  -- includes delivery_fee_cents.
  constraint payments_delivery_fee_phase1_check check (delivery_fee_cents = 0),
  constraint payments_currency_check check (currency = 'EGP'),
  constraint payments_method_check check (payment_method = 'card')
);

comment on table public.payments is
  'Paymob payment attempts (phase 1: cards, single orders). One row per attempt; history is never deleted. Written by service_role only (Edge Functions / RPCs); the client reads via the order_payment_summary view only.';
comment on column public.payments.creation_state is
  'Whether the Paymob Intention is known to exist. unknown = ambiguous create failure; a retry is blocked until resolved (same merchant_order_id retry, dashboard check, or webhook). confirmed requires all three Paymob ids; any other state requires all three NULL.';
comment on column public.payments.merchant_order_id is
  'Idempotency key sent to Paymob as merchant_order_id (the attempt id). Reused when retrying an unknown creation.';

-- One active attempt per order: 'pending' (checkout open) or 'authorized'
-- (money held, not captured). This index is a BACKSTOP only — the primary
-- mechanism is the reserve RPC (row + advisory lock) in phase 2.
create unique index if not exists payments_one_active_attempt_per_order
  on public.payments (order_id)
  where status in ('pending', 'authorized');

create index if not exists payments_order_history_idx
  on public.payments (order_id, created_at desc);
create index if not exists payments_paymob_order_idx
  on public.payments (paymob_order_id);

-- updated_at maintenance.
create or replace function public.set_payments_updated_at()
returns trigger language plpgsql set search_path to ''
as $function$
begin
  new.updated_at := now();
  return new;
end;
$function$;

drop trigger if exists trg_set_payments_updated_at on public.payments;
create trigger trg_set_payments_updated_at
before update on public.payments
for each row execute function public.set_payments_updated_at();

-- Trigger functions keep firing with EXECUTE revoked (repo precedent —
-- see Migration 2 §0); the revoke blocks direct calls only.
revoke execute on function public.set_payments_updated_at()
  from public, anon, authenticated;

-- RLS: enabled, NO policies for anon/authenticated. service_role and
-- postgres bypass RLS. Table-level access is granted explicitly below
-- (service_role: SELECT/INSERT/UPDATE, no DELETE); the client gets
-- nothing directly (it reads via the view in §4).
alter table public.payments enable row level security;
revoke all on public.payments from anon, authenticated, public;

-- Server access, explicit and deterministic: remove any pre-existing
-- table-level privileges first, then grant only what the payment backend
-- needs. DELETE is never granted; payment attempts are immutable history.
revoke all privileges on table public.payments from service_role;
grant select, insert, update on table public.payments to service_role;

-- --------------------------------------------------------------------------
-- 1b) Re-run convergence (v2 — fix 8): if v1 was already applied, the
-- CREATE TABLE above was skipped, so the new/changed definition would be
-- missing. These ALTERs bring a v1-applied table to the v2 definition;
-- on a fresh apply they are no-ops (bigint to bigint; drop + re-add of
-- the identical constraint). They must mirror §1 exactly — if §1 changes,
-- update this block too.
-- --------------------------------------------------------------------------
alter table public.payments alter column product_price_cents type bigint;
alter table public.payments alter column fee_cents type bigint;
alter table public.payments alter column delivery_fee_cents type bigint;
alter table public.payments alter column amount_cents type bigint;

alter table public.payments drop constraint if exists payments_creation_ids_check;
alter table public.payments add constraint payments_creation_ids_check check (
  (creation_state = 'confirmed'
   and paymob_intention_id is not null
   and paymob_order_id is not null
   and integration_id is not null)
  or
  (creation_state <> 'confirmed'
   and paymob_intention_id is null
   and paymob_order_id is null
   and integration_id is null)
);

alter table public.payments drop constraint if exists payments_paid_at_consistency_check;
alter table public.payments add constraint payments_paid_at_consistency_check check (
  (status in ('paid', 'refund_required', 'refunded')
   and paid_at is not null)
  or
  (status in ('pending', 'authorized', 'failed', 'expired',
              'void_required', 'voided')
   and paid_at is null)
);

alter table public.payments drop constraint if exists payments_transaction_id_consistency_check;
alter table public.payments add constraint payments_transaction_id_consistency_check check (
  (status in ('paid', 'authorized', 'refund_required', 'void_required',
              'refunded', 'voided')
   and paymob_transaction_id is not null)
  or
  (status = 'pending' and paymob_transaction_id is null)
  or
  (status in ('failed', 'expired'))
);

alter table public.payments drop constraint if exists payments_delivery_fee_phase1_check;
alter table public.payments add constraint payments_delivery_fee_phase1_check check (delivery_fee_cents = 0);

-- --------------------------------------------------------------------------
-- 2) paymob_webhook_events — append-only log of Paymob callbacks
-- --------------------------------------------------------------------------
create table if not exists public.paymob_webhook_events (
  id uuid primary key default gen_random_uuid(),
  -- Unique Paymob event id, IF the callback carries one (to be confirmed
  -- from the first real callback in TEST). NULL until confirmed.
  event_id text,
  paymob_transaction_id bigint not null,
  paymob_order_id bigint not null,
  event_kind text not null,
  -- SHA-256 of the canonical JSON of the full callback `obj`. The
  -- (paymob_transaction_id, event_kind, payload_hash) key is the
  -- FALLBACK dedup lookup: it catches an exact re-delivery of the same
  -- callback. It CANNOT distinguish two independent events that happen
  -- to carry identical payloads (same transaction, same kind, same
  -- payload) — that is why the lookup index below is NOT unique: a
  -- colliding second event must be INSERTED and routed to manual review
  -- (processing_outcome = 'needs_review'), never silently dropped. A
  -- unique index would make it unrecordable (its INSERT would fail
  -- with 23505). event_id, when Paymob supplies one, is the only
  -- reliable dedup key (see the unique index below).
  payload_hash text not null,
  payload jsonb not null,
  received_at timestamptz not null default now(),
  -- Outcome of processing this event. Set by the phase-2 webhook RPC in
  -- the SAME transaction as the payment-row update, together with
  -- processed_at (atomic processing: the event and its effect commit
  -- together or not at all). 'pending' = received, not yet processed;
  -- 'applied' = processed, payment updated; 'duplicate_ignored' = a
  -- confirmed re-delivery of an already-applied event, no state change;
  -- 'failed' = processing errored (kept for retry / manual inspection);
  -- 'needs_review' = ambiguous — e.g. a second independent event with
  -- an identical payload collided on the dedup index (see above).
  processing_outcome text not null default 'pending',
  processed_at timestamptz,

  constraint paymob_webhook_events_kind_check check (event_kind in (
    'payment_success', 'payment_failed', 'capture', 'refund', 'void', 'auth'
  )),
  constraint paymob_webhook_events_outcome_check check (processing_outcome in (
    'pending', 'applied', 'duplicate_ignored', 'failed', 'needs_review'
  ))
);

comment on table public.paymob_webhook_events is
  'Append-only log of Paymob webhook callbacks. Raw data (event_id, transaction/order ids, event_kind, payload_hash, payload, received_at) is NEVER modified or deleted — the trigger below blocks any UPDATE of those columns and any DELETE; only processed_at and processing_outcome may change. service_role has column-level UPDATE on those two fields only. Deduplication: event_id when available (reliable, unique index); else the (paymob_transaction_id, event_kind, payload_hash) lookup, which catches exact re-deliveries only and cannot distinguish two independent identical-payload events — a colliding second event is INSERTED and marked needs_review for a human to decide, never silently dropped. Dedup is enforced by the phase-2 RPC (advisory lock + lookup + outcome marking), not by a unique index on the fallback key. No client access.';

-- Deduplication keys (design doc §2b — corrected in v2, fix 5; index
-- corrected in v2.1):
-- event_id is the reliable key when Paymob supplies one: a repeated
-- event_id IS the same event, so the unique index below correctly
-- rejects the re-delivery (the first row already records it).
-- The fallback (paymob_transaction_id, event_kind, payload_hash) is a
-- LOOKUP index only, deliberately NOT unique: it cannot tell two
-- independent identical-payload events apart, and a unique index would
-- make the second one unrecordable (INSERT fails with 23505) — the
-- opposite of "never silently dropped". The phase-2 RPC enforces dedup
-- instead: it takes an advisory lock on the transaction id, looks up
-- the fallback key, and if a row already exists it INSERTS the new
-- delivery with processing_outcome = 'duplicate_ignored' (confirmed
-- re-delivery) or 'needs_review' (ambiguous collision) and touches no
-- payment row. Sandbox must confirm whether Paymob sends event_id at
-- all (test T-S1).
create unique index if not exists paymob_webhook_events_unique_event_id
  on public.paymob_webhook_events (event_id)
  where event_id is not null;
-- Convergence (v2.1): drop the unique fallback index if a v2 draft
-- created it, then create the plain lookup index.
drop index if exists paymob_webhook_events_unique_delivery;
create index if not exists paymob_webhook_events_delivery_lookup
  on public.paymob_webhook_events (paymob_transaction_id, event_kind, payload_hash);

create index if not exists paymob_webhook_events_transaction_idx
  on public.paymob_webhook_events (paymob_transaction_id, received_at desc);

-- Raw data is immutable. Only processed_at / processing_outcome may
-- change (set by the phase-2 webhook RPC when it processes the event).
create or replace function public.prevent_paymob_webhook_event_raw_change()
returns trigger language plpgsql set search_path to ''
as $function$
begin
  if TG_OP = 'DELETE' then
    raise exception 'paymob_webhook_events rows are never deleted (append-only audit log)' using errcode = '55000';
  end if;
  if new.event_id is distinct from old.event_id
     or new.paymob_transaction_id is distinct from old.paymob_transaction_id
     or new.paymob_order_id is distinct from old.paymob_order_id
     or new.event_kind is distinct from old.event_kind
     or new.payload_hash is distinct from old.payload_hash
     or new.payload is distinct from old.payload
     or new.received_at is distinct from old.received_at
     or new.id is distinct from old.id then
    raise exception 'paymob_webhook_events raw data is immutable; only processed_at / processing_outcome may change' using errcode = '55000';
  end if;
  return new;
end;
$function$;

-- Trigger functions keep firing with EXECUTE revoked (repo precedent —
-- see Migration 2 §0); the revoke blocks direct calls only.
revoke execute on function public.prevent_paymob_webhook_event_raw_change()
  from public, anon, authenticated;

drop trigger if exists trg_paymob_webhook_events_immutable on public.paymob_webhook_events;
create trigger trg_paymob_webhook_events_immutable
before update or delete on public.paymob_webhook_events
for each row execute function public.prevent_paymob_webhook_event_raw_change();

alter table public.paymob_webhook_events enable row level security;
revoke all on public.paymob_webhook_events from anon, authenticated, public;
-- Server access, explicit and deterministic. The Edge Function inserts
-- and reads callback records. The backend may update ONLY the processing
-- metadata; raw callback data and row deletion remain forbidden. This is
-- column-level UPDATE, not table-level UPDATE, and matches the live TEST
-- grants verified on 2026-12-03. The Phase-2 RPC still performs the
-- payment-state transition atomically with these metadata updates.
revoke all privileges on table public.paymob_webhook_events from service_role;
revoke update (id, event_id, paymob_transaction_id, paymob_order_id,
               event_kind, payload_hash, payload, received_at,
               processing_outcome, processed_at)
  on table public.paymob_webhook_events from service_role;
grant select, insert on table public.paymob_webhook_events to service_role;
grant update (processing_outcome, processed_at)
  on table public.paymob_webhook_events to service_role;

-- --------------------------------------------------------------------------
-- 2b) Re-run convergence (v2 — fix 8): if v1 was already applied, the
-- CREATE TABLE above was skipped and the new column/check would be missing.
-- --------------------------------------------------------------------------
alter table public.paymob_webhook_events
  add column if not exists processing_outcome text not null default 'pending';
alter table public.paymob_webhook_events
  drop constraint if exists paymob_webhook_events_outcome_check;
alter table public.paymob_webhook_events
  add constraint paymob_webhook_events_outcome_check check (processing_outcome in (
    'pending', 'applied', 'duplicate_ignored', 'failed', 'needs_review'
  ));

-- --------------------------------------------------------------------------
-- 3) product_orders — payment columns (phase 1, single orders only)
-- --------------------------------------------------------------------------
alter table public.product_orders
  add column if not exists payment_status text not null default 'unpaid',
  add column if not exists paid_at timestamptz,
  add column if not exists delivery_sla_deadline timestamptz,
  add column if not exists admin_review_required boolean not null default false,
  add column if not exists admin_review_reason text;

-- Converge the CHECK even if payment_status already existed without it.
alter table public.product_orders
  drop constraint if exists product_orders_payment_status_check;
alter table public.product_orders
  add constraint product_orders_payment_status_check
  check (payment_status in ('unpaid', 'paid', 'refunded'));

-- These fields are server-managed. Existing authenticated order updates
-- remain limited to the separately-granted order status column.
revoke update (payment_status, paid_at, delivery_sla_deadline,
                admin_review_required, admin_review_reason)
  on table public.product_orders from public, anon, authenticated;

comment on column public.product_orders.payment_status is
  'Payment state, separate from order status. Server-managed; authenticated clients have no UPDATE privilege on this column. Updated only by trusted backend payment processing. unpaid / paid / refunded.';
comment on column public.product_orders.delivery_sla_deadline is
  'Deadline for the seller to hand the product over (to the buyer or the courier): paid_at + 72 hours. Set when payment is confirmed. Overdue orders are flagged for admin review, never auto-refunded.';
comment on column public.product_orders.admin_review_required is
  'True when the order needs a manual admin review (e.g. seller missed the 72h handover deadline). The order keeps its status; no automatic refund.';

-- --------------------------------------------------------------------------
-- 4) order_payment_summary — the ONLY read path for buyer/seller
-- --------------------------------------------------------------------------
-- Definer view (security_invoker = false, stated explicitly): it runs as
-- the owner (postgres) and enforces row security through its OWN WHERE
-- clause. security_invoker = true is deliberately NOT used: it would
-- require a SELECT grant on the raw payments table, which would expose
-- the Paymob identifiers on direct access. The raw tables have no
-- grants to anon/authenticated at all (see §1 and §2).
-- security_barrier = true (v2, fix 3): the planner cannot push caller
-- predicates below the view's own buyer/seller filter. Owner pinned
-- explicitly to postgres with ALTER VIEW below (v2, fix 3) instead of
-- relying on the migration running as postgres.
create or replace view public.order_payment_summary
with (security_invoker = false, security_barrier = true)
as
select
  o.id as order_id,
  o.payment_status,
  o.paid_at,
  o.delivery_sla_deadline,
  o.admin_review_required,
  p.product_price_cents,
  p.fee_cents,
  p.delivery_fee_cents,
  p.amount_cents,
  p.currency,
  p.status as attempt_status,
  p.created_at as attempt_created_at
from public.product_orders o
left join lateral (
  select pp.product_price_cents, pp.fee_cents, pp.delivery_fee_cents,
         pp.amount_cents, pp.currency, pp.status, pp.created_at
  from public.payments pp
  where pp.order_id = o.id
  order by pp.created_at desc
  limit 1
) p on true
where o.buyer_id = auth.uid() or o.seller_id = auth.uid();

comment on view public.order_payment_summary is
  'Safe payment-status read path for buyer/seller. Exposes ONLY the breakdown and the status — no Paymob identifiers (no paymob_order_id, paymob_intention_id, paymob_transaction_id, integration_id) and no webhook payloads. Row filter: the caller must be the buyer or the seller of the order. security_invoker = false (runs as owner, postgres); security_barrier = true (the planner cannot push caller predicates below the view''s own buyer/seller filter). Owner pinned explicitly to postgres. service_role reads the raw tables instead.';

alter view public.order_payment_summary
  set (security_invoker = false, security_barrier = true);
alter view public.order_payment_summary owner to postgres;

revoke all privileges on public.order_payment_summary
  from anon, authenticated, public, service_role;
grant select on public.order_payment_summary to authenticated;

-- --------------------------------------------------------------------------
-- 5) payment_attempts_needing_review — admin review helper (server only)
-- --------------------------------------------------------------------------
-- Lists attempts that need a manual review: unknown creation, authorized
-- only, refund_required, void_required. Server-side only: SELECT is
-- granted explicitly to service_role and to nobody else
-- (anon/authenticated/public revoked below). Owner pinned explicitly to
-- postgres (ALTER VIEW below); the view runs as owner
-- (security_invoker = false) with security_barrier = true, so the grant
-- to service_role is what makes it readable from Edge Functions / the
-- SQL editor.
create or replace view public.payment_attempts_needing_review
with (security_invoker = false, security_barrier = true)
as
select
  p.id as payment_id,
  p.order_id,
  p.status,
  p.creation_state,
  p.paymob_order_id,
  p.paymob_transaction_id,
  p.amount_cents,
  p.currency,
  p.created_at,
  p.updated_at,
  p.last_error
from public.payments p
where p.creation_state = 'unknown'
   or p.status in ('authorized', 'refund_required', 'void_required');

comment on view public.payment_attempts_needing_review is
  'Attempts needing a manual review: unknown creation, authorized-only, refund_required, void_required. Server-side only: SELECT granted explicitly to service_role; anon/authenticated/public have no access. Owner pinned explicitly to postgres (ALTER VIEW below); the view runs as owner (security_invoker = false) and security_barrier = true. No client access.';

-- Owner pinned explicitly to postgres (v2.1), like order_payment_summary.
alter view public.payment_attempts_needing_review
  set (security_invoker = false, security_barrier = true);
alter view public.payment_attempts_needing_review owner to postgres;

revoke all privileges on public.payment_attempts_needing_review
  from anon, authenticated, public, service_role;
grant select on public.payment_attempts_needing_review to service_role;