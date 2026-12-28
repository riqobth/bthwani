-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.customer_synthetic_topup(subject uuid, provider text, transfer_ref uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
    SELECT jsonb_build_object('provider',t.provider,'reference',t.transfer_ref,'status',t.status,
      'personId',t.person_id,'currency',t.currency,'grossMinor',t.gross,'feeMinor',t.fee,
      'netMinor',t.net,'entryId',t.entry_id)
    FROM finance.synthetic_topups t JOIN identity.identity_links l ON l.person_id=t.person_id
    WHERE l.provider_subject=$1 AND t.provider=$2 AND t.transfer_ref=$3;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_synthetic_topup(subject uuid, provider text, transfer_ref uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_synthetic_topup(subject uuid, provider text, transfer_ref uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_synthetic_topup(subject uuid, provider text, transfer_ref uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE result jsonb;
BEGIN
    PERFORM 1 FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
    WHERE l.provider_subject=$1 AND o.state='active' FOR SHARE OF l,o;
    IF NOT FOUND THEN RAISE EXCEPTION 'operator authorization required' USING ERRCODE='42501'; END IF;
    SELECT jsonb_build_object('provider',t.provider,'reference',t.transfer_ref,'status',t.status,
      'personId',t.person_id,'currency',t.currency,'grossMinor',t.gross,'feeMinor',t.fee,
      'netMinor',t.net,'entryId',t.entry_id) INTO result
    FROM finance.synthetic_topups t WHERE t.provider=$2 AND t.transfer_ref=$3 AND t.status IN ('confirmed','failed');
    RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_synthetic_topup(subject uuid, provider text, transfer_ref uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_synthetic_topup(subject uuid, provider text, transfer_ref uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.reconcile_synthetic_topup(operator_subject uuid, provider text, transfer_ref uuid, wallet_ref uuid, outcome text, currency text, gross bigint, fee bigint, net bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    p_subject ALIAS FOR $1;
    p_provider ALIAS FOR $2;
    p_transfer ALIAS FOR $3;
    p_wallet ALIAS FOR $4;
    p_outcome ALIAS FOR $5;
    p_currency ALIAS FOR $6;
    p_gross ALIAS FOR $7;
    p_fee ALIAS FOR $8;
    p_net ALIAS FOR $9;
    target bigint;
    row_data finance.synthetic_topups%ROWTYPE;
    clearing_id bigint;
    customer_id bigint;
    expense_id bigint;
    posted_id bigint;
BEGIN
    PERFORM 1 FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
    WHERE l.provider_subject=p_subject AND o.state='active' FOR SHARE OF l,o;
    IF NOT FOUND THEN RAISE EXCEPTION 'operator authorization required' USING ERRCODE='42501'; END IF;
    IF p_provider IS NULL OR p_provider NOT IN ('synthetic-a','synthetic-b')
       OR p_transfer IS NULL OR p_transfer='00000000-0000-0000-0000-000000000000'
       OR p_wallet IS NULL OR p_wallet='00000000-0000-0000-0000-000000000000'
       OR p_outcome IS NULL OR p_outcome NOT IN ('pending','confirmed','failed')
       OR p_currency IS NULL OR p_currency !~ '^[A-Z]{3}$'
       OR p_gross IS NULL OR p_gross NOT BETWEEN 1 AND 9007199254740991
       OR p_fee IS NULL OR p_fee < 0 OR p_fee >= p_gross
       OR p_net IS NULL OR p_net <> p_gross-p_fee THEN
        RAISE EXCEPTION 'invalid synthetic evidence' USING ERRCODE='22023';
    END IF;
    -- Serialize an original provider reference before looking up its immutable intent.
    PERFORM pg_advisory_xact_lock(hashtextextended('finance:synthetic:'||p_provider||':'||p_transfer::text,0));
    SELECT b.person_id INTO target FROM finance.synthetic_wallet_bindings b
    WHERE b.role='customer' AND b.provider=p_provider AND b.wallet_ref=p_wallet;
    IF NOT FOUND THEN RAISE EXCEPTION 'unbound synthetic wallet' USING ERRCODE='22023'; END IF;
    PERFORM 1 FROM identity.people WHERE id=target FOR UPDATE;
    -- Recheck the immutable binding after locking the person. All wallet
    -- changes and new transfers serialize on this person.
    PERFORM 1 FROM finance.synthetic_wallet_bindings b
      WHERE b.role='customer' AND b.provider=p_provider AND b.wallet_ref=p_wallet AND b.person_id=target FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'wallet binding changed' USING ERRCODE='23505'; END IF;
    SELECT t.* INTO row_data FROM finance.synthetic_topups t
    WHERE t.provider=p_provider AND t.transfer_ref=p_transfer FOR UPDATE;
    IF FOUND THEN
        IF row_data.wallet_ref<>p_wallet OR row_data.person_id<>target OR row_data.currency<>p_currency
           OR row_data.gross<>p_gross OR row_data.fee<>p_fee OR row_data.net<>p_net
           OR (row_data.status<>'pending' AND row_data.status<>p_outcome) THEN
            RAISE EXCEPTION 'conflicting synthetic transfer' USING ERRCODE='23505';
        END IF;
        IF row_data.status=p_outcome THEN
            RETURN jsonb_build_object('provider',p_provider,'reference',p_transfer,'status',row_data.status,
              'personId',target,'currency',p_currency,'grossMinor',p_gross,'feeMinor',p_fee,
              'netMinor',p_net,'entryId',row_data.entry_id);
        END IF;
    ELSE
        -- Once a replacement is approved, new transfers must use the latest
        -- wallet. Previously recorded transfers retain their original owner.
        IF EXISTS (SELECT FROM finance.synthetic_wallet_versions v
          WHERE v.role='customer' AND v.person_id=target AND v.provider=p_provider)
          AND NOT EXISTS (SELECT FROM finance.synthetic_wallet_versions v
            WHERE v.role='customer' AND v.person_id=target AND v.provider=p_provider AND v.wallet_ref=p_wallet
              AND v.version=(SELECT max(x.version) FROM finance.synthetic_wallet_versions x
                WHERE x.role='customer' AND x.person_id=target AND x.provider=p_provider)) THEN
            RAISE EXCEPTION 'retired wallet cannot receive new transfers' USING ERRCODE='23505';
        END IF;
        INSERT INTO finance.synthetic_topups(provider,transfer_ref,wallet_ref,person_id,currency,gross,fee,net,status)
        VALUES(p_provider,p_transfer,p_wallet,target,p_currency,p_gross,p_fee,p_net,'pending');
    END IF;
    IF p_outcome='confirmed' THEN
        clearing_id:=finance.ensure_account('platform',0,'clearing',p_currency);
        customer_id:=finance.ensure_account('customer',target,'available',p_currency);
        IF p_fee>0 THEN expense_id:=finance.ensure_account('platform',0,'expense',p_currency); END IF;
        PERFORM id FROM finance.accounts WHERE id IN (clearing_id,customer_id,expense_id) ORDER BY id FOR UPDATE;
        -- All amounts are exposed as safe JSON integers. Check the resulting
        -- balances while the affected accounts are locked, before any posting.
        IF EXISTS (SELECT FROM finance.accounts WHERE
            (id=customer_id AND balance_minor::numeric+p_gross>9007199254740991) OR
            (id=clearing_id AND balance_minor::numeric-p_net < -9007199254740991) OR
            (id=expense_id AND balance_minor::numeric-p_fee < -9007199254740991)) THEN
            RAISE EXCEPTION 'synthetic balance exceeds supported range' USING ERRCODE='22003';
        END IF;
        posted_id:=finance.next_entry('synthetic_topup:'||p_provider||':'||p_transfer::text,'topup',target,p_currency,p_gross);
        INSERT INTO finance.postings(entry_id,account_id,amount_minor)
        VALUES(posted_id,clearing_id,-p_net),(posted_id,customer_id,p_gross);
        IF p_fee>0 THEN
            INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(posted_id,expense_id,-p_fee);
            UPDATE finance.accounts SET balance_minor=balance_minor-p_fee WHERE id=expense_id;
        END IF;
        UPDATE finance.accounts SET balance_minor=balance_minor-p_net WHERE id=clearing_id;
        UPDATE finance.accounts SET balance_minor=balance_minor+p_gross WHERE id=customer_id;
    END IF;
    UPDATE finance.synthetic_topups t SET status=p_outcome,entry_id=posted_id
    WHERE t.provider=p_provider AND t.transfer_ref=p_transfer;
    RETURN jsonb_build_object('provider',p_provider,'reference',p_transfer,'status',p_outcome,
      'personId',target,'currency',p_currency,'grossMinor',p_gross,'feeMinor',p_fee,
      'netMinor',p_net,'entryId',posted_id);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.reconcile_synthetic_topup(operator_subject uuid, provider text, transfer_ref uuid, wallet_ref uuid, outcome text, currency text, gross bigint, fee bigint, net bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.reconcile_synthetic_topup(operator_subject uuid, provider text, transfer_ref uuid, wallet_ref uuid, outcome text, currency text, gross bigint, fee bigint, net bigint) TO scope_runtime;
