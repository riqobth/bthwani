-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_coupon_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF expected_version IS NULL OR expected_version !~ '^[a-f0-9]{64}$' THEN RETURN '400'::jsonb; END IF;
 -- Scope the caller before checking which kind of order exists.
 PERFORM 1 FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,op;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 IF EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order)
 THEN RETURN '409'::jsonb; END IF;
 RETURN finance.record_return_coupon_attestation(subject,target_order,target_item,expected_version,coupon_reviewed);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.attest_return_coupon_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.attest_return_coupon_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.record_return_coupon_attestation(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; snapshot jsonb; current_version text;
BEGIN
    IF expected_version IS NULL OR expected_version !~ '^[a-f0-9]{64}$' THEN RETURN '400'::jsonb; END IF;

    SELECT op.id INTO actor FROM identity.identity_links l
    JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
    WHERE l.provider_subject=subject FOR SHARE OF op,l;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    -- Payment hold, release and settlement serialize on this same order.
    PERFORM 1 FROM commerce.orders WHERE id=target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    -- The legacy writer cannot attest coupon terms it did not display.
    IF (EXISTS (SELECT FROM promotions.order_redemptions WHERE order_id=target_order))
       IS DISTINCT FROM coupon_reviewed THEN RETURN '409'::jsonb; END IF;
    PERFORM 1 FROM promotions.order_redemptions WHERE order_id=target_order FOR SHARE;
    PERFORM 1 FROM commerce.order_items WHERE order_id=target_order ORDER BY item_id FOR SHARE;
    snapshot:=finance.return_evidence_snapshot(target_order,target_item);
    IF snapshot IS NULL THEN RETURN '404'::jsonb; END IF;
    current_version:=finance.return_evidence_version(snapshot);
    IF current_version<>expected_version THEN RETURN '409'::jsonb; END IF;
    INSERT INTO finance.return_evidence_attestations(order_id,item_id,evidence_version,snapshot,attested_by)
    VALUES(target_order,target_item,current_version,snapshot,actor)
    ON CONFLICT(order_id,item_id,evidence_version) DO NOTHING;
    RETURN finance.return_evidence_attestation(target_order,target_item,current_version);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.record_return_coupon_attestation(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT finance.attest_return_coupon_evidence(subject,target_order,target_item,expected_version,false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.attest_return_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.attest_return_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_measured_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, reviewed_quantity jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM 1 FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,op;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 IF reviewed_quantity IS NULL OR reviewed_quantity IS DISTINCT FROM
   commerce.measured_quantity_projection(target_order,target_item)
 THEN RETURN '409'::jsonb; END IF;
 RETURN finance.record_return_coupon_attestation(subject,target_order,target_item,expected_version,false);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.attest_return_measured_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, reviewed_quantity jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.attest_return_measured_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, reviewed_quantity jsonb) TO scope_runtime;
