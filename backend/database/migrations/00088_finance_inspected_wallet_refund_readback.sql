-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.customer_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
    WHERE o.id=target_order AND l.provider_subject=subject) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.customer_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
    WHERE o.id=target_order AND l.provider_subject=subject) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.partial_inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.inspected_wallet_refund_json(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
  SELECT jsonb_build_object('status','recorded','requestId',r.request_id,'orderId',r.order_id,
    'itemId',r.item_id,'currency',r.currency,'amountMinor',r.amount_minor,
    'walletMinor',r.amount_minor,'cashMinor',0,'merchantMinor',r.merchant_minor,'platformMinor',r.platform_minor,'holdEntryId',r.hold_entry_id,
    'settlementEntryId',r.settlement_entry_id,'refundEntryId',r.refund_entry_id,
    'evidenceVersion',r.evidence_version,'reason',r.reason,'recordedAt',r.recorded_at)
  FROM finance.inspected_wallet_refunds r WHERE r.order_id=target_order AND r.item_id=target_item AND r.reason='full_return_verified';
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.inspected_wallet_refund_json(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.partial_inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.partial_inspected_wallet_refund_json(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
  SELECT jsonb_build_object('status','recorded','soldQuantity',r.sold_quantity,'returnedQuantity',r.returned_quantity,'requestId',r.request_id,'orderId',r.order_id,
    'itemId',r.item_id,'currency',r.currency,'amountMinor',r.amount_minor,
    'walletMinor',r.amount_minor,'cashMinor',0,'merchantMinor',r.merchant_minor,'platformMinor',r.platform_minor,'holdEntryId',r.hold_entry_id,
    'settlementEntryId',r.settlement_entry_id,'refundEntryId',r.refund_entry_id,
    'evidenceVersion',r.evidence_version,'reason',r.reason,'recordedAt',r.recorded_at)
  FROM finance.inspected_wallet_refunds r WHERE r.order_id=target_order AND r.item_id=target_item AND r.reason='partial_return_verified';
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_json(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.read_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; actor bigint;
BEGIN
  actor:=finance.synthetic_refund_approver(subject);
  IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
  result:=finance.inspected_wallet_refund_json(target_order,target_item);
  IF result IS NOT NULL THEN RETURN result; END IF;
  result:=finance.inspected_wallet_refund_candidate(target_order,target_item);
  IF jsonb_typeof(result)='object' THEN
    IF actor IN ((result->>'customerPerson')::bigint,(result->>'merchantPerson')::bigint) THEN RETURN '403'::jsonb; END IF;
    RETURN result-ARRAY['customerAccount','merchantAccount','revenueAccount','merchantNet','fee','customerPerson','merchantPerson'];
  END IF;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.read_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; actor bigint;
BEGIN
  actor:=finance.synthetic_refund_approver(subject);
  IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
  result:=finance.partial_inspected_wallet_refund_json(target_order,target_item);
  IF result IS NOT NULL THEN RETURN result; END IF;
  result:=finance.partial_inspected_wallet_refund_candidate(target_order,target_item);
  IF jsonb_typeof(result)='object' THEN
    IF actor IN ((result->>'customerPerson')::bigint,(result->>'merchantPerson')::bigint) THEN RETURN '403'::jsonb; END IF;
    RETURN result-ARRAY['customerAccount','merchantAccount','revenueAccount','merchantNet','fee','customerPerson','merchantPerson'];
  END IF;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;
