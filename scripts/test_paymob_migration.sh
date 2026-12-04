#!/usr/bin/env bash
set -euo pipefail

MIGRATION="supabase/migrations/20261204133128_create_paymob_payments.sql"
if [[ ! -f "$MIGRATION" ]]; then
  echo "Missing Paymob migration candidate: $MIGRATION" >&2
  exit 1
fi

# This is a disposable PostgreSQL fixture. It does not connect to Supabase
# MAIN or TEST and contains no TEST user/order identifiers.
psql -X -v ON_ERROR_STOP=1 <<'SQL'
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN BYPASSRLS;

CREATE SCHEMA auth;
CREATE FUNCTION auth.uid()
RETURNS uuid
LANGUAGE sql
STABLE
AS $$
  SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;

CREATE TABLE public.product_orders (
  id uuid PRIMARY KEY,
  buyer_id uuid NOT NULL,
  seller_id uuid NOT NULL,
  agreed_price numeric NOT NULL
);
INSERT INTO public.product_orders (id, buyer_id, seller_id, agreed_price)
VALUES (
  '10000000-0000-0000-0000-000000000001',
  '20000000-0000-0000-0000-000000000002',
  '30000000-0000-0000-0000-000000000003',
  250
);
ALTER TABLE public.product_orders ENABLE ROW LEVEL SECURITY;
SQL

psql -X -v ON_ERROR_STOP=1 -f "$MIGRATION"

psql -X -v ON_ERROR_STOP=1 <<'SQL'
-- T1 / T12: catalog, data types, constraints, indexes, RLS and view ownership.
DO $$
DECLARE
  v_count integer;
  v_enabled boolean;
  v_owner text;
BEGIN
  SELECT count(*) INTO v_count
  FROM information_schema.columns
  WHERE table_schema='public' AND table_name='payments'
    AND column_name IN ('product_price_cents','fee_cents','delivery_fee_cents','amount_cents')
    AND data_type='bigint';
  IF v_count <> 4 THEN RAISE EXCEPTION 'T1 FAIL: expected four bigint amount columns, got %', v_count; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='payments'
      AND column_name='fee_percent' AND data_type='integer'
  ) THEN RAISE EXCEPTION 'T1 FAIL: fee_percent must be integer'; END IF;

  SELECT relrowsecurity INTO v_enabled FROM pg_class WHERE oid='public.payments'::regclass;
  IF NOT v_enabled THEN RAISE EXCEPTION 'T12 FAIL: RLS not enabled on payments'; END IF;
  SELECT relrowsecurity INTO v_enabled FROM pg_class WHERE oid='public.paymob_webhook_events'::regclass;
  IF NOT v_enabled THEN RAISE EXCEPTION 'T12 FAIL: RLS not enabled on webhook events'; END IF;

  SELECT pg_get_userbyid(c.relowner) INTO v_owner
  FROM pg_class c WHERE c.oid='public.order_payment_summary'::regclass;
  IF v_owner <> 'postgres' THEN RAISE EXCEPTION 'T-M1 FAIL: order summary owner is %', v_owner; END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='order_payment_summary'
      AND (column_name LIKE 'paymob%' OR column_name='integration_id')
  ) THEN RAISE EXCEPTION 'T-M1-E FAIL: Paymob identifiers exposed in buyer/seller view'; END IF;

  IF NOT has_table_privilege('authenticated','public.order_payment_summary','SELECT')
     OR has_table_privilege('anon','public.order_payment_summary','SELECT')
     OR has_table_privilege('authenticated','public.payments','SELECT')
     OR has_table_privilege('authenticated','public.paymob_webhook_events','SELECT')
     OR has_table_privilege('authenticated','public.payment_attempts_needing_review','SELECT') THEN
    RAISE EXCEPTION 'T13 FAIL: client/server view grants are not correctly isolated';
  END IF;

  IF NOT has_column_privilege('service_role','public.paymob_webhook_events','processing_outcome','UPDATE')
     OR NOT has_column_privilege('service_role','public.paymob_webhook_events','processed_at','UPDATE')
     OR has_column_privilege('service_role','public.paymob_webhook_events','payload','UPDATE')
     OR has_table_privilege('service_role','public.paymob_webhook_events','DELETE')
     OR has_table_privilege('service_role','public.payments','DELETE') THEN
    RAISE EXCEPTION 'T7/T13 FAIL: service_role grants are too broad or incomplete';
  END IF;

  IF NOT has_table_privilege('service_role','public.payments','INSERT')
     OR NOT has_table_privilege('service_role','public.payments','UPDATE')
     OR NOT has_table_privilege('service_role','public.payment_attempts_needing_review','SELECT') THEN
    RAISE EXCEPTION 'T13/T-M1-H FAIL: server role grants are incomplete';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='payments_one_active_attempt_per_order')
     OR NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='paymob_webhook_events_unique_event_id')
     OR NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public' AND indexname='paymob_webhook_events_delivery_lookup') THEN
    RAISE EXCEPTION 'T12 FAIL: expected payment/webhook indexes are missing';
  END IF;
END;
$$;

-- T2: creation IDs must be all present for confirmed and all absent otherwise.
SET ROLE service_role;
DO $$
BEGIN
  INSERT INTO public.payments
    (order_id, merchant_order_id, product_price_cents, fee_cents, delivery_fee_cents,
     amount_cents, status, creation_state, paymob_order_id, paymob_intention_id,
     integration_id, paymob_transaction_id)
  VALUES
    ('10000000-0000-0000-0000-000000000001','ci-t2-valid',25000,2000,0,27000,
     'authorized','confirmed',111,'ci-intention',222,999);
  UPDATE public.payments SET status='failed'
  WHERE merchant_order_id='ci-t2-valid';

  BEGIN
    INSERT INTO public.payments
      (order_id, merchant_order_id, product_price_cents, fee_cents, delivery_fee_cents,
       amount_cents, status, creation_state, paymob_order_id, integration_id)
    VALUES
      ('10000000-0000-0000-0000-000000000001','ci-t2-missing',25000,2000,0,27000,
       'authorized','confirmed',111,222);
    RAISE EXCEPTION 'T2 FAIL: confirmed attempt with missing intention id was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.payments
      (order_id, merchant_order_id, product_price_cents, fee_cents, delivery_fee_cents,
       amount_cents, status, creation_state, paymob_order_id)
    VALUES
      ('10000000-0000-0000-0000-000000000001','ci-t2-partial',25000,2000,0,27000,
       'failed','failed',111);
    RAISE EXCEPTION 'T2 FAIL: partial IDs in failed state were accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END;
$$;

-- T3 / T4: 8% half-up fee and amount sum; invalid fee must fail.
DO $$
DECLARE v_fee bigint; v_amount bigint;
BEGIN
  INSERT INTO public.payments
    (order_id, merchant_order_id, product_price_cents, fee_percent, fee_cents,
     delivery_fee_cents, amount_cents)
  VALUES
    ('10000000-0000-0000-0000-000000000001','ci-t3-valid',3333,8,267,0,3600);
  SELECT fee_cents, amount_cents INTO v_fee, v_amount
  FROM public.payments WHERE merchant_order_id='ci-t3-valid';
  IF v_fee <> 267 OR v_amount <> 3600 THEN
    RAISE EXCEPTION 'T3 FAIL: expected fee=267 amount=3600, got fee=% amount=%',v_fee,v_amount;
  END IF;
  UPDATE public.payments SET status='failed' WHERE merchant_order_id='ci-t3-valid';

  BEGIN
    INSERT INTO public.payments
      (order_id, merchant_order_id, product_price_cents, fee_cents, delivery_fee_cents, amount_cents)
    VALUES
      ('10000000-0000-0000-0000-000000000001','ci-t3-invalid',25000,1999,0,26999);
    RAISE EXCEPTION 'T3 FAIL: invalid fee formula was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END;
$$;

-- T5 / T6: paid_at and transaction-ID consistency.
DO $$
BEGIN
  BEGIN
    INSERT INTO public.payments
      (order_id, merchant_order_id, product_price_cents, fee_cents, delivery_fee_cents,
       amount_cents, paid_at)
    VALUES
      ('10000000-0000-0000-0000-000000000001','ci-t5-pending-paidat',25000,2000,0,27000,now());
    RAISE EXCEPTION 'T5 FAIL: pending attempt with paid_at was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.payments
      (order_id, merchant_order_id, product_price_cents, fee_cents, delivery_fee_cents,
       amount_cents, status, creation_state, paymob_order_id, paymob_intention_id, integration_id)
    VALUES
      ('10000000-0000-0000-0000-000000000001','ci-t6-no-tx',25000,2000,0,27000,
       'authorized','confirmed',111,'ci-intention-2',222);
    RAISE EXCEPTION 'T6 FAIL: authorized attempt without transaction ID was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.payments
      (order_id, merchant_order_id, product_price_cents, fee_cents, delivery_fee_cents,
       amount_cents, paymob_transaction_id)
    VALUES
      ('10000000-0000-0000-0000-000000000001','ci-t6-pending-tx',25000,2000,0,27000,999);
    RAISE EXCEPTION 'T6 FAIL: pending attempt with transaction ID was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END;
$$;

-- T7 / T8 / T9: webhook raw data is immutable, metadata can be updated,
-- event_id is unique, fallback key remains a non-unique lookup, outcomes are checked.
INSERT INTO public.paymob_webhook_events
  (event_id,paymob_transaction_id,paymob_order_id,event_kind,payload_hash,payload)
VALUES
  ('ci-event-1',9001,8001,'payment_success','ci-hash-1','{"obj":{"success":true}}');

UPDATE public.paymob_webhook_events
SET processing_outcome='applied', processed_at=now()
WHERE event_id='ci-event-1';

DO $$
BEGIN
  BEGIN
    INSERT INTO public.paymob_webhook_events
      (event_id,paymob_transaction_id,paymob_order_id,event_kind,payload_hash,payload)
    VALUES
      ('ci-event-1',9001,8001,'payment_success','ci-hash-1','{"obj":{"success":true}}');
    RAISE EXCEPTION 'T8 FAIL: duplicate event_id was accepted';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.paymob_webhook_events
      (paymob_transaction_id,paymob_order_id,event_kind,payload_hash,payload,processing_outcome)
    VALUES
      (9002,8002,'capture','ci-collision','{"obj":{"capture":true}}','invalid_outcome');
    RAISE EXCEPTION 'T9 FAIL: invalid processing outcome was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END;
$$;

-- The fallback tuple is deliberately NOT unique: both deliveries must be recorded.
INSERT INTO public.paymob_webhook_events
  (paymob_transaction_id,paymob_order_id,event_kind,payload_hash,payload)
VALUES
  (9003,8003,'capture','ci-fallback','{"obj":{"capture":true}}'),
  (9003,8003,'capture','ci-fallback','{"obj":{"capture":true}}');
DO $$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.paymob_webhook_events
  WHERE paymob_transaction_id=9003 AND event_kind='capture' AND payload_hash='ci-fallback';
  IF v_count <> 2 THEN RAISE EXCEPTION 'T8 FAIL: fallback deliveries were not both recorded'; END IF;
END;
$$;

-- service_role may update only processing metadata; it cannot edit raw payload or delete.
SET ROLE service_role;
DO $$
BEGIN
  UPDATE public.paymob_webhook_events
  SET processing_outcome='applied', processed_at=now()
  WHERE event_id='ci-event-1';

  BEGIN
    UPDATE public.paymob_webhook_events SET payload='{"tampered":true}' WHERE event_id='ci-event-1';
    RAISE EXCEPTION 'T7 FAIL: service_role changed raw webhook payload';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    DELETE FROM public.paymob_webhook_events WHERE event_id='ci-event-1';
    RAISE EXCEPTION 'T7 FAIL: service_role deleted webhook history';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$$;
RESET ROLE;

-- Even postgres is stopped by the append-only trigger from changing raw fields.
DO $$
BEGIN
  BEGIN
    UPDATE public.paymob_webhook_events SET payload='{"tampered":true}' WHERE event_id='ci-event-1';
    RAISE EXCEPTION 'T7 FAIL: raw webhook trigger did not fire';
  EXCEPTION WHEN SQLSTATE '55000' THEN NULL;
  END;
END;
$$;

-- T10: unknown creation appears in the review view; plain pending does not.
SET ROLE service_role;
INSERT INTO public.payments
  (order_id,merchant_order_id,product_price_cents,fee_cents,delivery_fee_cents,amount_cents,creation_state)
VALUES
  ('10000000-0000-0000-0000-000000000001','ci-t10-unknown',25000,2000,0,27000,'unknown');
DO $$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.payment_attempts_needing_review
  WHERE order_id='10000000-0000-0000-0000-000000000001' AND creation_state='unknown';
  IF v_count <> 1 THEN RAISE EXCEPTION 'T10 FAIL: unknown attempt missing from review view'; END IF;
END;
$$;
UPDATE public.payments SET status='failed', creation_state='failed' WHERE merchant_order_id='ci-t10-unknown';

INSERT INTO public.payments
  (order_id,merchant_order_id,product_price_cents,fee_cents,delivery_fee_cents,amount_cents)
VALUES
  ('10000000-0000-0000-0000-000000000001','ci-t10-plain',25000,2000,0,27000);
DO $$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.payment_attempts_needing_review
  WHERE order_id='10000000-0000-0000-0000-000000000001' AND creation_state='not_attempted';
  IF v_count <> 0 THEN RAISE EXCEPTION 'T10 FAIL: plain pending attempt incorrectly flagged'; END IF;
END;
$$;
UPDATE public.payments SET status='failed' WHERE merchant_order_id='ci-t10-plain';

-- T13: server can write payment attempts but cannot delete; client cannot read raw tables.
INSERT INTO public.payments
  (order_id,merchant_order_id,product_price_cents,fee_cents,delivery_fee_cents,amount_cents)
VALUES
  ('10000000-0000-0000-0000-000000000001','ci-t13-service',25000,2000,0,27000);
UPDATE public.payments SET status='failed' WHERE merchant_order_id='ci-t13-service';
DO $$
BEGIN
  BEGIN
    DELETE FROM public.payments WHERE merchant_order_id='ci-t13-service';
    RAISE EXCEPTION 'T13 FAIL: service_role deleted payment history';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$$;
RESET ROLE;

SET ROLE authenticated;
DO $$
DECLARE v_count integer;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','20000000-0000-0000-0000-000000000002',true);
  SELECT count(*) INTO v_count FROM public.order_payment_summary
  WHERE order_id='10000000-0000-0000-0000-000000000001';
  IF v_count <> 1 THEN RAISE EXCEPTION 'T-M1-A FAIL: buyer cannot see own order'; END IF;

  PERFORM set_config('request.jwt.claim.sub','30000000-0000-0000-0000-000000000003',true);
  SELECT count(*) INTO v_count FROM public.order_payment_summary
  WHERE order_id='10000000-0000-0000-0000-000000000001';
  IF v_count <> 1 THEN RAISE EXCEPTION 'T-M1-B FAIL: seller cannot see own order'; END IF;

  PERFORM set_config('request.jwt.claim.sub','40000000-0000-0000-0000-000000000004',true);
  SELECT count(*) INTO v_count FROM public.order_payment_summary
  WHERE order_id='10000000-0000-0000-0000-000000000001';
  IF v_count <> 0 THEN RAISE EXCEPTION 'T-M1-C FAIL: third party can see another order'; END IF;

  BEGIN
    PERFORM (SELECT count(*) FROM public.payments);
    RAISE EXCEPTION 'T-M1-F FAIL: authenticated read raw payments';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    PERFORM (SELECT count(*) FROM public.paymob_webhook_events);
    RAISE EXCEPTION 'T-M1-F FAIL: authenticated read raw webhook events';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    PERFORM (SELECT count(*) FROM public.payment_attempts_needing_review);
    RAISE EXCEPTION 'T-M1-G FAIL: authenticated read review view';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$$;
RESET ROLE;

SET ROLE anon;
DO $$
BEGIN
  BEGIN
    PERFORM (SELECT count(*) FROM public.order_payment_summary);
    RAISE EXCEPTION 'T-M1-D FAIL: anon read buyer/seller view';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$$;
RESET ROLE;

-- T10 cleanup must leave no unknown rows before the isolated T-M1-H check.
SET ROLE service_role;
DO $tm1h_cleanup$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.payments WHERE creation_state='unknown';
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'T10 cleanup left % unknown rows before T-M1-H', v_count;
  END IF;
END;
$tm1h_cleanup$;

-- Leave one unknown attempt for the server-only review-view grant assertion.
INSERT INTO public.payments
  (order_id,merchant_order_id,product_price_cents,fee_cents,delivery_fee_cents,amount_cents,creation_state)
VALUES
  ('10000000-0000-0000-0000-000000000001','ci-tm1h-unknown',25000,2000,0,27000,'unknown');
DO $$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.payment_attempts_needing_review
  WHERE order_id='10000000-0000-0000-0000-000000000001' AND creation_state='unknown';
  IF v_count <> 1 THEN RAISE EXCEPTION 'T-M1-H FAIL: expected exactly one unknown review row, got %', v_count; END IF;
END;
$$;
RESET ROLE;

\echo 'PASS: Paymob Migration 1 disposable PostgreSQL checks completed.'
SQL
