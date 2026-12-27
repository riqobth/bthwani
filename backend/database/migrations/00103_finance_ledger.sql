-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.ensure_account(o_type text, o_id bigint, a_kind text, curr text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    acc_id bigint;
BEGIN
    SELECT id INTO acc_id
    FROM finance.accounts
    WHERE owner_type = o_type AND owner_id = o_id AND account_kind = a_kind AND currency = curr;
    IF FOUND THEN RETURN acc_id; END IF;

    LOOP
        INSERT INTO finance.accounts (id, owner_type, owner_id, account_kind, currency)
        VALUES (nextval('finance.account_ids'), o_type, o_id, a_kind, curr)
        ON CONFLICT DO NOTHING
        RETURNING id INTO acc_id;
        IF FOUND THEN RETURN acc_id; END IF;

        SELECT id INTO acc_id
        FROM finance.accounts
        WHERE owner_type = o_type AND owner_id = o_id AND account_kind = a_kind AND currency = curr;
        IF FOUND THEN RETURN acc_id; END IF;
    END LOOP;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.ensure_account(o_type text, o_id bigint, a_kind text, curr text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_shopping_evidence_filtered(subject uuid, before_id bigint, policy_only boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; next_id bigint;
BEGIN
 PERFORM 1 FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,o;
 IF NOT FOUND THEN RAISE EXCEPTION 'Finance access denied' USING ERRCODE='42501'; END IF;
 IF policy_only IS NULL OR (before_id IS NOT NULL AND (before_id<1 OR before_id>9007199254740991)) THEN
  RAISE EXCEPTION 'Invalid evidence filter or cursor' USING ERRCODE='22023'; END IF;
 WITH candidates AS (
  SELECT e.id,shopping.finance_custody_evidence(e.id) AS evidence
  FROM fulfillment.shopping_group_events e
  WHERE e.action IN ('confirm_delivery','receive_return') AND (before_id IS NULL OR e.id<before_id)
    AND (NOT policy_only OR e.action='confirm_delivery')
 ), page AS (
  SELECT id,evidence,row_number() OVER (ORDER BY id DESC) AS n
  FROM candidates WHERE evidence IS NOT NULL ORDER BY id DESC LIMIT 51
 )
 SELECT coalesce(jsonb_agg(evidence ORDER BY id DESC) FILTER (WHERE n<=50),'[]'::jsonb),
  CASE WHEN count(*)>50 THEN min(id) FILTER (WHERE n<=50) END
 INTO result,next_id FROM page;
 RETURN jsonb_build_object('items',result,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_shopping_evidence_filtered(subject uuid, before_id bigint, policy_only boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_shopping_evidence_filtered(subject uuid, before_id bigint, policy_only boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.next_entry(idem_key text, ref_type text, ref_id bigint, curr text, amt bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    entry_id bigint;
BEGIN
    LOOP
        INSERT INTO finance.journal_entries (id, idempotency_key, reference_type, reference_id, currency, amount_minor)
        VALUES (nextval('finance.entry_ids'), idem_key, ref_type, ref_id, curr, amt)
        ON CONFLICT (id) DO NOTHING
        RETURNING id INTO entry_id;
        EXIT WHEN FOUND;
    END LOOP;
    RETURN entry_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.next_entry(idem_key text, ref_type text, ref_id bigint, curr text, amt bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_account_reconciliation(subject uuid, target_account bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
      'accountId',a.id,'currency',a.currency,'recordedMinor',a.balance_minor::text,
      'postedMinor',p.posted::text,'differenceMinor',(a.balance_minor::numeric-p.posted)::text,
      'currencyMismatchCount',p.mismatches::text,
      'status',CASE WHEN p.mismatches>0 THEN 'currency_mismatch'
                    WHEN a.balance_minor::numeric<>p.posted THEN 'balance_mismatch' ELSE 'matched' END)
    FROM finance.accounts a
    CROSS JOIN LATERAL (
      SELECT coalesce(sum(x.amount_minor) FILTER (WHERE j.currency=a.currency),0)::numeric AS posted,
             count(*) FILTER (WHERE j.currency<>a.currency) AS mismatches
      FROM finance.postings x JOIN finance.journal_entries j ON j.id=x.entry_id
      WHERE x.account_id=a.id
    ) p
    WHERE a.id=target_account AND EXISTS (
      SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
      WHERE l.provider_subject=subject AND o.state='active'
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_account_reconciliation(subject uuid, target_account bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_account_reconciliation(subject uuid, target_account bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_entry_reconciliation(subject uuid, target_entry bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('entryId',j.id,'currency',j.currency,
  'debitMinor',p.debits::text,'creditMinor',p.credits::text,'postingCount',p.count::text,
  'currencyMismatchCount',p.mismatches::text,
  'status',CASE WHEN p.mismatches>0 THEN 'currency_mismatch'
                WHEN p.count<2 THEN 'missing_postings'
                WHEN p.debits<>p.credits OR p.debits=0 THEN 'unbalanced' ELSE 'balanced' END)
 FROM finance.journal_entries j
 CROSS JOIN LATERAL (
  SELECT coalesce(sum(-x.amount_minor::numeric) FILTER(WHERE a.currency=j.currency AND x.amount_minor<0),0) AS debits,
   coalesce(sum(x.amount_minor::numeric) FILTER(WHERE a.currency=j.currency AND x.amount_minor>0),0) AS credits,
   count(*) AS count,count(*) FILTER(WHERE a.currency<>j.currency) AS mismatches
  FROM finance.postings x JOIN finance.accounts a ON a.id=x.account_id WHERE x.entry_id=j.id
 ) p
 WHERE j.id=target_entry AND EXISTS(
  SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
  WHERE l.provider_subject=subject AND o.state='active');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_entry_reconciliation(subject uuid, target_entry bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_entry_reconciliation(subject uuid, target_entry bigint) TO scope_runtime;
