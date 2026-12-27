-- Corrupt only disposable fixture postings inside a transaction that is rolled back.
BEGIN;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE receipt jsonb;
BEGIN
 receipt:=finance.read_order_payment_attempt('00000000-0000-4000-8000-000000000102',900104,
   '00000000-0000-4000-8000-000000000301');
 IF receipt->>'state' IS DISTINCT FROM 'settled' THEN RAISE EXCEPTION 'valid payment readback failed: %',receipt; END IF;
 receipt:=finance.read_order_payment_attempt('00000000-0000-4000-8000-000000000102',900105,
   '00000000-0000-4000-8000-000000000305');
 IF receipt->>'state' IS DISTINCT FROM 'released' THEN RAISE EXCEPTION 'valid release readback failed: %',receipt; END IF;
 receipt:=finance.read_order_payment_attempt('00000000-0000-4000-8000-000000000102',900108,
   '00000000-0000-4000-8000-000000000308');
 IF receipt->>'state' IS DISTINCT FROM 'settled' THEN RAISE EXCEPTION 'valid mixed readback failed: %',receipt; END IF;
END;
$$;
RESET ROLE;
DO $$
BEGIN
 IF NOT finance.has_verified_order_payment(900104) OR NOT finance.has_verified_order_payment(900106)
   OR NOT finance.has_verified_order_payment(900108)
 THEN RAISE EXCEPTION 'valid wallet, cash or mixed settlement not verified'; END IF;
END;
$$;
UPDATE finance.postings SET amount_minor=amount_minor+1 WHERE entry_id=9001063 AND account_id=900105;
UPDATE finance.postings SET amount_minor=amount_minor+1 WHERE entry_id=9001082 AND account_id=900105;
DO $$
BEGIN
 IF finance.has_verified_order_payment(900106) OR finance.has_verified_order_payment(900108)
 THEN RAISE EXCEPTION 'corrupt cash or mixed collection verified'; END IF;
END;
$$;
UPDATE finance.postings SET amount_minor=amount_minor+1 WHERE entry_id=9001041 AND account_id=900101;
DO $$
BEGIN
 IF finance.has_verified_order_payment(900104) THEN RAISE EXCEPTION 'corrupt wallet source verified'; END IF;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 IF finance.read_order_payment_attempt('00000000-0000-4000-8000-000000000102',900108,
   '00000000-0000-4000-8000-000000000308') IS DISTINCT FROM '503'::jsonb
 THEN RAISE EXCEPTION 'corrupt mixed collection accepted'; END IF;
END;
$$;
RESET ROLE;
UPDATE finance.postings SET amount_minor=amount_minor+1 WHERE entry_id=9001052 AND account_id=900101;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 IF finance.read_order_payment_attempt('00000000-0000-4000-8000-000000000102',900105,
   '00000000-0000-4000-8000-000000000305') IS DISTINCT FROM '503'::jsonb
 THEN RAISE EXCEPTION 'corrupt release was accepted'; END IF;
END;
$$;
RESET ROLE;
UPDATE finance.postings SET amount_minor=amount_minor+1 WHERE entry_id=9001041 AND account_id=900101;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 IF finance.read_order_payment_attempt('00000000-0000-4000-8000-000000000102',900104,
   '00000000-0000-4000-8000-000000000301') IS DISTINCT FROM '503'::jsonb
 THEN RAISE EXCEPTION 'corrupt hold was accepted'; END IF;
END;
$$;
RESET ROLE;
UPDATE finance.postings SET amount_minor=amount_minor-1 WHERE entry_id=9001041 AND account_id=900101;
UPDATE finance.postings SET amount_minor=amount_minor+1 WHERE entry_id=9001042 AND account_id=900102;
DO $$
BEGIN
 IF finance.has_verified_order_payment(900104) THEN RAISE EXCEPTION 'corrupt settlement marked verified'; END IF;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 IF finance.read_order_payment_attempt('00000000-0000-4000-8000-000000000102',900104,
   '00000000-0000-4000-8000-000000000301') IS DISTINCT FROM '503'::jsonb
 THEN RAISE EXCEPTION 'corrupt settlement was accepted'; END IF;
END;
$$;
ROLLBACK;
