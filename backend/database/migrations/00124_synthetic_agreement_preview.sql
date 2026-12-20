-- +goose Up
-- Read-only comparisons of existing synthetic versions. No financial evidence
-- or agreement lifecycle state is created by this function.
-- +goose StatementBegin
CREATE FUNCTION finance.preview_operator_agreements(subject uuid, target_store bigint, sample_minor bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE result jsonb;
BEGIN
    IF sample_minor IS NULL OR sample_minor NOT BETWEEN 0 AND 9007199254740991 OR
       NOT EXISTS (SELECT FROM identity.identity_links l JOIN operators.operators op
                   ON op.person_id=l.person_id AND op.state='active' WHERE l.provider_subject=subject) OR
       NOT EXISTS (SELECT FROM merchants.stores WHERE id=target_store) THEN
        RETURN NULL;
    END IF;
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'version',jsonb_build_object('versionId',v.id,'storeId',v.store_id,'currency',v.currency,
          'commissionBps',v.commission_bps,'commissionBasis',v.commission_basis,'collector',v.collector,
          'paymentMode',v.payment_mode,'rounding',v.rounding,'effectiveFrom',lower(v.effective),
          'effectiveUntil',upper(v.effective),'scope',v.scope,'consented',c.version_id IS NOT NULL,
          'reviewed',r.version_id IS NOT NULL,'scheduled',a.version_id IS NOT NULL),
        'totalMinor',sample_minor,
        'commissionMinor',div(sample_minor::numeric*v.commission_bps::numeric,10000)::bigint,
        'merchantMinor',sample_minor-div(sample_minor::numeric*v.commission_bps::numeric,10000)::bigint
    ) ORDER BY lower(v.effective) DESC,v.id), '[]'::jsonb) INTO result
    FROM finance.store_agreement_versions v
    LEFT JOIN finance.agreement_consents c ON c.version_id=v.id
    LEFT JOIN finance.agreement_reviews r ON r.version_id=v.id
    LEFT JOIN finance.agreement_activations a ON a.version_id=v.id
    WHERE v.store_id=target_store AND v.scope='synthetic_preview';
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.preview_operator_agreements(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.preview_operator_agreements(uuid,bigint,bigint) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves agreement evidence.
