-- +goose Up
-- Synthetic Merchant consent only. No authority to propose, review or activate
-- agreements, and no real-world commercial consent is granted.
-- +goose StatementBegin
CREATE FUNCTION finance.list_merchant_agreement_versions(subject uuid, target_store bigint)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'versionId', v.id, 'storeId', v.store_id, 'currency', v.currency,
           'commissionBps', v.commission_bps, 'commissionBasis', v.commission_basis,
           'collector', v.collector, 'paymentMode', v.payment_mode, 'rounding', v.rounding,
           'effectiveFrom', lower(v.effective), 'effectiveUntil', upper(v.effective),
           'scope', v.scope, 'consented', c.version_id IS NOT NULL,
           'reviewed', r.version_id IS NOT NULL, 'scheduled', a.version_id IS NOT NULL
           ) ORDER BY lower(v.effective), v.id), '[]'::jsonb)
    FROM finance.store_agreement_versions v
    JOIN merchants.store_owners o ON o.store_id=v.store_id
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=v.store_id AND g.revoked_at IS NULL
    LEFT JOIN finance.agreement_consents c ON c.version_id=v.id
    LEFT JOIN finance.agreement_reviews r ON r.version_id=v.id
    LEFT JOIN finance.agreement_activations a ON a.version_id=v.id
    WHERE v.store_id=target_store AND v.scope='synthetic_preview'
    ;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_merchant_agreement_versions(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_merchant_agreement_versions(uuid,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.consent_merchant_agreement_version(subject uuid, target_store bigint, target_version uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor bigint;
    expiry timestamptz;
    prior_actor bigint;
    receipt uuid;
BEGIN
    -- Recheck live scope before readback or write. Version locking serializes
    -- identical attempts; owner/grant locks coordinate revocation.
    SELECT m.person_id, upper(v.effective) INTO actor, expiry
    FROM finance.store_agreement_versions v
    JOIN merchants.store_owners o ON o.store_id=v.store_id
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=v.store_id AND g.revoked_at IS NULL
    WHERE v.id=target_version AND v.store_id=target_store AND v.scope='synthetic_preview'
    FOR UPDATE OF v FOR SHARE OF o,m,l,g;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT c.person_id,c.evidence_ref INTO prior_actor,receipt
    FROM finance.agreement_consents c WHERE c.version_id=target_version;
    IF FOUND THEN
        IF prior_actor<>actor THEN RETURN '00000000-0000-0000-0000-000000000000'::uuid; END IF;
        RETURN receipt;
    END IF;
    IF expiry<=clock_timestamp() THEN RETURN '00000000-0000-0000-0000-000000000000'::uuid; END IF;
    INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
    VALUES(target_version,actor,gen_random_uuid()) RETURNING evidence_ref INTO receipt;
    RETURN receipt;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.consent_merchant_agreement_version(uuid,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.consent_merchant_agreement_version(uuid,bigint,uuid) TO scope_runtime;
