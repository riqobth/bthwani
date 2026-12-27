-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.payout_post(request_id uuid, role text, owner_id bigint, currency text, amount bigint, phase text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE src bigint; dst bigint; entry bigint; balance bigint; dest_balance bigint; source_kind text;
BEGIN
  IF $2 NOT IN ('merchant','captain') OR $2 IS NULL OR $3 IS NULL OR $3<1
     OR $5 IS NULL OR $5 NOT BETWEEN 1 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid payout posting' USING ERRCODE='22023'; END IF;
  source_kind:=CASE WHEN $2='captain' THEN 'earned' ELSE 'available' END;
  IF $6='hold' THEN
    src:=finance.ensure_account($2,$3,source_kind,$4);
    dst:=finance.ensure_account($2,$3,'payout_escrow',$4);
  ELSIF $6='release' THEN
    src:=finance.ensure_account($2,$3,'payout_escrow',$4);
    dst:=finance.ensure_account($2,$3,source_kind,$4);
  ELSIF $6='settle' THEN
    src:=finance.ensure_account($2,$3,'payout_escrow',$4);
    dst:=finance.ensure_account('platform',0,'clearing',$4);
  ELSE RAISE EXCEPTION 'invalid payout phase' USING ERRCODE='22023'; END IF;
  PERFORM id FROM finance.accounts WHERE id IN (src,dst) ORDER BY id FOR UPDATE;
  SELECT balance_minor INTO balance FROM finance.accounts WHERE id=src;
  SELECT balance_minor INTO dest_balance FROM finance.accounts WHERE id=dst;
  IF $2='captain' AND $6='hold' THEN balance:=balance-finance.cod_reserved_minor(src); END IF;
  IF balance<$5 THEN RAISE EXCEPTION 'insufficient payout balance' USING ERRCODE='23505'; END IF;
  IF dest_balance::numeric+$5>9007199254740991 THEN
    RAISE EXCEPTION 'payout balance exceeds supported range' USING ERRCODE='22003'; END IF;
  entry:=finance.next_entry('synthetic_payout:'||$1::text||':'||$6,'payout_'||$6,$3,$4,$5);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,src,-$5),(entry,dst,$5);
  UPDATE finance.accounts SET balance_minor=balance_minor-$5 WHERE id=src;
  UPDATE finance.accounts SET balance_minor=balance_minor+$5 WHERE id=dst;
  RETURN entry;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.payout_post(request_id uuid, role text, owner_id bigint, currency text, amount bigint, phase text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_payout_post(request_id uuid, merchant_id bigint, currency text, amount bigint, phase text) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
  SELECT finance.payout_post($1,'merchant',$2,$3,$4,$5);
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_payout_post(request_id uuid, merchant_id bigint, currency text, amount bigint, phase text) FROM PUBLIC;
