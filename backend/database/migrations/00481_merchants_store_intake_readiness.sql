-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION merchants.owner_store_intake_readiness(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE offers jsonb; suspended boolean; contact_only boolean; marketplace boolean;
BEGIN
 IF NOT EXISTS(SELECT FROM merchants.owner_availability WHERE provider_subject=subject AND store_id=target)
 THEN RETURN NULL; END IF;
 offers:=catalog.store_offer_readiness(subject,target);
 IF offers IS NULL THEN RETURN NULL; END IF;
 SELECT coalesce((SELECT state='suspended' FROM merchants.store_suspension_decisions
  WHERE store_id=target ORDER BY revision DESC LIMIT 1),false) INTO suspended;
 SELECT marketplace_consent INTO marketplace FROM merchants.store_drafts WHERE store_id=target;
 contact_only:=coalesce((merchants.public_store_business_contact(target)->>'contactOnly')::boolean,false);
 -- The Merchant receives the state, without private Operator decision details.
 RETURN offers||jsonb_build_object('storeId',target,'suspended',suspended,'contactOnly',contact_only,
  'marketplace',marketplace,'orderable',(offers->>'orderable')::boolean AND NOT contact_only,
  'asOf',statement_timestamp());
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.owner_store_intake_readiness(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.owner_store_intake_readiness(subject uuid,target bigint) TO scope_runtime;
