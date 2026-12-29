-- +goose Up
-- Only explicitly published business details are exposed. No identity contact fallback.
-- +goose StatementBegin
CREATE FUNCTION merchants.public_store_business_contact(store_id bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('contactOnly',coalesce(b.contact_only,false),'phone',b.phone,'whatsapp',b.whatsapp)
 FROM merchants.published_stores s
 LEFT JOIN LATERAL (
  SELECT contact_only,phone,whatsapp FROM merchants.store_business_contact_versions v
  WHERE v.store_id=s.id ORDER BY v.revision DESC LIMIT 1
 ) b ON true
 WHERE s.id=public_store_business_contact.store_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.public_store_business_contact(store_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.public_store_business_contact(store_id bigint) TO scope_runtime;

-- This lock is retained until order commit and serializes contact-only changes.
-- +goose StatementBegin
CREATE FUNCTION merchants.checkout_store_contact_only(store_id bigint) RETURNS boolean
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result boolean;
BEGIN
 -- Concurrent checkouts may proceed together; a contact change takes the exclusive lock.
 PERFORM pg_advisory_xact_lock_shared(hashtextextended('bthwani.store-business-contact:'||store_id::text,0));
 SELECT b.contact_only INTO result FROM merchants.store_business_contact_versions b
 WHERE b.store_id=checkout_store_contact_only.store_id ORDER BY b.revision DESC LIMIT 1;
 RETURN coalesce(result,false);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.checkout_store_contact_only(store_id bigint) FROM PUBLIC;
