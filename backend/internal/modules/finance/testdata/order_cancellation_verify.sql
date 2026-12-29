-- Run after refund_seed.sql in the disposable verification database.
BEGIN;
DO $$
BEGIN
 IF finance.order_cancellation_effect(900104) IS DISTINCT FROM 'review'
   OR finance.order_cancellation_effect(900106) IS DISTINCT FROM 'review'
   OR finance.order_cancellation_effect(900108) IS DISTINCT FROM 'review'
   OR finance.order_cancellation_effect(-1) IS DISTINCT FROM 'review'
 THEN RAISE EXCEPTION 'Settled, collected, or unknown orders must require review'; END IF;
END $$;
-- Construct synthetic pre-collection states without modifying the original fixture.
SET LOCAL session_replication_role=replica;
UPDATE commerce.orders SET status='pending' WHERE id IN (900101,900104,900108);
DELETE FROM finance.postings WHERE entry_id IN (9001011,9001012,9001042,9001082,9001083);
DELETE FROM finance.journal_entries WHERE id IN (9001011,9001012,9001042,9001082,9001083);
DELETE FROM finance.cod_custody WHERE order_id=900108;
DELETE FROM finance.cod_reservations WHERE order_id=900108;
UPDATE finance.accounts SET balance_minor=650 WHERE id=900103;
UPDATE finance.accounts SET balance_minor=0 WHERE id=900101;
SET LOCAL session_replication_role=origin;
DO $$
BEGIN
 IF finance.order_cancellation_effect(900101) IS DISTINCT FROM 'unpaid'
   OR finance.order_cancellation_effect(900104) IS DISTINCT FROM 'held'
   OR finance.order_cancellation_effect(900108) IS DISTINCT FROM 'held'
 THEN RAISE EXCEPTION 'Unpaid and exact wallet/mixed holds were not recognized'; END IF;
END $$;
SET LOCAL session_replication_role=replica;
UPDATE finance.order_commission_terms SET commission_bps=commission_bps+1 WHERE order_id=900104;
SET LOCAL session_replication_role=origin;
DO $$
BEGIN
 IF finance.order_cancellation_effect(900104) IS DISTINCT FROM 'review'
 THEN RAISE EXCEPTION 'Mismatched agreement terms must require review'; END IF;
END $$;
SET LOCAL session_replication_role=replica;
UPDATE finance.order_commission_terms SET commission_bps=commission_bps-1 WHERE order_id=900104;
UPDATE finance.postings SET amount_minor=amount_minor+1 WHERE entry_id=9001081 AND account_id=900101;
SET LOCAL session_replication_role=origin;
DO $$
BEGIN
 IF finance.order_cancellation_effect(900108) IS DISTINCT FROM 'review'
 THEN RAISE EXCEPTION 'Corrupt mixed hold must require review'; END IF;
END $$;
SET LOCAL session_replication_role=replica;
UPDATE finance.postings SET amount_minor=amount_minor-1 WHERE entry_id=9001081 AND account_id=900101;
UPDATE commerce.orders SET status='cancelled' WHERE id IN (900101,900104,900108);
SET LOCAL session_replication_role=origin;
DO $$
DECLARE actor uuid:='00000000-0000-4000-8000-000000000102';
BEGIN
 IF finance.release_cancellation_effect(actor,900101) IS DISTINCT FROM 'unpaid'
   OR finance.release_cancellation_effect(actor,900104) IS DISTINCT FROM 'released'
   OR finance.release_cancellation_effect(actor,900108) IS DISTINCT FROM 'released'
   OR finance.release_cancellation_effect(actor,900104) IS DISTINCT FROM 'released'
   OR finance.release_cancellation_effect(actor,900108) IS DISTINCT FROM 'released'
 THEN RAISE EXCEPTION 'Cancellation release or replay failed'; END IF;
 IF (SELECT balance_minor FROM finance.accounts WHERE id=900103)<>0
   OR (SELECT balance_minor FROM finance.accounts WHERE id=900101)<>650
 THEN RAISE EXCEPTION 'Cancellation must return exactly the original held shares once'; END IF;
 BEGIN
   PERFORM finance.release_cancellation_effect('00000000-0000-4000-8000-000000000999',900104);
   RAISE EXCEPTION 'Unauthorized release accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END $$;
ROLLBACK;
