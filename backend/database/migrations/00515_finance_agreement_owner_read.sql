-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.list_merchant_agreement_versions(subject uuid,target_store bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT (SELECT coalesce(jsonb_agg(jsonb_build_object(
  'versionId',v.id,'storeId',v.store_id,'currency',v.currency,'commissionBps',v.commission_bps,
  'commissionBasis',v.commission_basis,'collector',v.collector,'paymentMode',v.payment_mode,'rounding',v.rounding,
  'effectiveFrom',lower(v.effective),'effectiveUntil',upper(v.effective),'scope',v.scope,
  'consented',c.version_id IS NOT NULL,'reviewed',c.version_id IS NOT NULL AND r.version_id IS NOT NULL,
  'scheduled',c.version_id IS NOT NULL AND a.version_id IS NOT NULL
 ) ORDER BY lower(v.effective),v.id),'[]'::jsonb)
 FROM finance.store_agreement_versions v
 LEFT JOIN finance.agreement_owner_consents c ON c.version_id=v.id AND c.person_id=m.person_id
  AND c.generation=finance.store_ownership_generation(target_store)
 LEFT JOIN finance.agreement_reviews r ON r.version_id=v.id
 LEFT JOIN finance.agreement_activations a ON a.version_id=v.id
 WHERE v.store_id=target_store AND v.scope='synthetic_preview')
 FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_merchant_agreement_versions(subject uuid,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_merchant_agreement_versions(subject uuid,target_store bigint) TO scope_runtime;
