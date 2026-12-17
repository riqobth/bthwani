-- +goose Up
CREATE TABLE finance.return_evidence_attestations (
    order_id bigint NOT NULL,
    item_id bigint NOT NULL,
    evidence_version text NOT NULL CHECK (evidence_version ~ '^[a-f0-9]{64}$'),
    snapshot jsonb NOT NULL CHECK (jsonb_typeof(snapshot)='object'),
    attested_by bigint NOT NULL REFERENCES operators.operators(id),
    attested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (order_id,item_id,evidence_version),
    FOREIGN KEY (order_id,item_id) REFERENCES commerce.return_inspections(order_id,item_id)
);
REVOKE ALL ON finance.return_evidence_attestations FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.return_evidence_snapshot(target_order bigint,target_item bigint)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $$
    SELECT jsonb_build_object('detail',jsonb_build_object(
              'orderId',o.id,'storeId',o.store_id,'itemId',p.item_id,'title',i.title,'unit',i.unit,
              'soldQuantity',i.quantity,'returnedQuantity',p.quantity,'condition',p.condition,'inspectedAt',p.inspected_at,
              'reason',r.reason,'currency',o.currency,'orderTotalMinor',o.total_minor,'lineTotalMinor',i.line_total_minor,
              'paymentState',CASE
                WHEN h.id IS NOT NULL AND (h.reference_type<>'order_hold' OR h.reference_id<>o.id OR h.currency<>o.currency OR h.amount_minor<>o.total_minor)
                  OR x.id IS NOT NULL AND (x.reference_type<>'order_release' OR x.reference_id<>o.id OR x.currency<>o.currency OR x.amount_minor<>o.total_minor)
                  OR s.id IS NOT NULL AND (s.reference_type<>'order_settle' OR s.reference_id<>o.id OR s.currency<>o.currency OR s.amount_minor<>o.total_minor)
                  OR x.id IS NOT NULL AND s.id IS NOT NULL
                  OR h.id IS NULL AND (x.id IS NOT NULL OR s.id IS NOT NULL)
                  OR o.total_minor=0 AND h.id IS NOT NULL THEN 'evidence_conflict'
                WHEN o.total_minor=0 THEN 'not_required'
                WHEN x.id IS NOT NULL THEN 'released'
                WHEN s.id IS NOT NULL THEN 'settled'
                WHEN h.id IS NOT NULL THEN 'held'
                ELSE 'no_evidence' END,
              'holdEntryId',CASE WHEN h.reference_type='order_hold' AND h.reference_id=o.id THEN h.id END,
              'releaseEntryId',CASE WHEN x.reference_type='order_release' AND x.reference_id=o.id THEN x.id END,
              'settlementEntryId',CASE WHEN s.reference_type='order_settle' AND s.reference_id=o.id THEN s.id END),
        'hold',jsonb_build_array(h.id,h.reference_type,h.reference_id,h.currency,h.amount_minor),
        'release',jsonb_build_array(x.id,x.reference_type,x.reference_id,x.currency,x.amount_minor),
        'settlement',jsonb_build_array(s.id,s.reference_type,s.reference_id,s.currency,s.amount_minor))
            FROM commerce.return_inspections p
            JOIN commerce.orders o ON o.id=p.order_id
            JOIN commerce.order_items i ON i.order_id=p.order_id AND i.item_id=p.item_id
            JOIN commerce.after_delivery_reviews r ON r.order_id=p.order_id
            LEFT JOIN finance.journal_entries h ON h.idempotency_key='order_hold:' || p.order_id::text
            LEFT JOIN finance.journal_entries x ON x.idempotency_key='order_release:' || p.order_id::text
            LEFT JOIN finance.journal_entries s ON s.idempotency_key='order_settle:' || p.order_id::text
    WHERE p.order_id=target_order AND p.item_id=target_item AND p.inspected_at IS NOT NULL;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.return_evidence_version(snapshot jsonb)
RETURNS text LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog AS $$
    SELECT encode(sha256(convert_to(snapshot::text,'UTF8')),'hex');
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.return_evidence_attestation(target_order bigint,target_item bigint,current_version text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $$
    SELECT jsonb_build_object('version',current_version,
        'state',CASE WHEN count(*) FILTER (WHERE a.evidence_version=current_version)>0 THEN 'recorded'
                     WHEN count(*)>0 THEN 'changed' ELSE 'pending' END,
        'recordedAt',max(a.attested_at) FILTER (WHERE a.evidence_version=current_version))
    FROM finance.return_evidence_attestations a WHERE a.order_id=target_order AND a.item_id=target_item;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.read_return_payment_evidence_page(subject uuid,before_order bigint,before_item bigint,include_attestation boolean)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE cutoff timestamptz;
BEGIN
    IF NOT EXISTS (SELECT FROM identity.identity_links l
        JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
        WHERE l.provider_subject=subject) THEN RETURN '403'::jsonb; END IF;
    IF (before_order IS NULL)<>(before_item IS NULL) THEN RETURN '400'::jsonb; END IF;
    IF before_order IS NOT NULL THEN
        SELECT inspected_at INTO cutoff FROM commerce.return_inspections
        WHERE order_id=before_order AND item_id=before_item AND inspected_at IS NOT NULL;
        IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    END IF;

    RETURN (
        WITH selected AS MATERIALIZED (
            SELECT r.order_id,r.item_id,r.quantity,r.condition,r.inspected_at
            FROM commerce.return_inspections r
            WHERE r.inspected_at IS NOT NULL AND (cutoff IS NULL OR
                (r.inspected_at,r.order_id,r.item_id)<(cutoff,before_order,before_item))
            ORDER BY r.inspected_at DESC,r.order_id DESC,r.item_id DESC LIMIT 21
        ),
        page AS (
            SELECT * FROM selected ORDER BY inspected_at DESC,order_id DESC,item_id DESC LIMIT 20
        ),
        snapshots AS MATERIALIZED (
            SELECT p.order_id,p.item_id,p.inspected_at,finance.return_evidence_snapshot(p.order_id,p.item_id) AS snapshot
            FROM page p
        ),
        evidence AS (
            SELECT e.order_id,e.item_id,e.inspected_at,(e.snapshot->'detail') ||
              CASE WHEN include_attestation THEN jsonb_build_object('attestation',
                  finance.return_evidence_attestation(e.order_id,e.item_id,finance.return_evidence_version(e.snapshot)))
              ELSE '{}'::jsonb END AS detail
            FROM snapshots e
        )
        SELECT jsonb_build_object('items',coalesce(jsonb_agg(detail ORDER BY inspected_at DESC,order_id DESC,item_id DESC),'[]'::jsonb),
          'more',(SELECT count(*)>20 FROM selected)) FROM evidence
    );
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.read_return_payment_evidence(subject uuid,before_order bigint,before_item bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT finance.read_return_payment_evidence_page(subject,before_order,before_item,false);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_evidence(subject uuid,target_order bigint,target_item bigint,expected_version text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
    snapshot:=finance.return_evidence_snapshot(target_order,target_item);
    IF snapshot IS NULL THEN RETURN '404'::jsonb; END IF;
    current_version:=finance.return_evidence_version(snapshot);
    IF current_version<>expected_version THEN RETURN '409'::jsonb; END IF;
    INSERT INTO finance.return_evidence_attestations(order_id,item_id,evidence_version,snapshot,attested_by)
    VALUES(target_order,target_item,current_version,snapshot,actor)
    ON CONFLICT(order_id,item_id,evidence_version) DO NOTHING;
    RETURN finance.return_evidence_attestation(target_order,target_item,current_version);
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION finance.return_evidence_snapshot(bigint,bigint) FROM PUBLIC,scope_runtime;
REVOKE ALL ON FUNCTION finance.return_evidence_version(jsonb) FROM PUBLIC,scope_runtime;
REVOKE ALL ON FUNCTION finance.return_evidence_attestation(bigint,bigint,text) FROM PUBLIC,scope_runtime;
REVOKE ALL ON FUNCTION finance.read_return_payment_evidence_page(uuid,bigint,bigint,boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION finance.attest_return_evidence(uuid,bigint,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.read_return_payment_evidence_page(uuid,bigint,bigint,boolean) TO scope_runtime;
GRANT EXECUTE ON FUNCTION finance.attest_return_evidence(uuid,bigint,bigint,text) TO scope_runtime;
