-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION merchants.lock_store_business_contact(store_id bigint) RETURNS void
 LANGUAGE sql VOLATILE SET search_path TO 'pg_catalog' AS $$
 SELECT pg_advisory_xact_lock(hashtextextended('bthwani.store-business-contact:'||store_id::text,0));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.lock_store_business_contact(store_id bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.business_contact_owner(subject uuid,store_id bigint) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; actor bigint;
BEGIN
 -- Checkout locks the Person before taking the Store contact lock. Acquire
 -- the compatible foreign-key lock here before any contact or grant locks.
 SELECT p.id INTO person FROM identity.people p
 JOIN identity.identity_links l ON l.person_id=p.id
 WHERE l.provider_subject=subject FOR KEY SHARE OF p;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=business_contact_owner.store_id AND m.person_id=person FOR SHARE OF o,m,l,g;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.business_contact_owner(subject uuid,store_id bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.business_contact_json(store_id bigint,revision bigint,contact_only boolean,phone text,whatsapp text) RETURNS jsonb
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('storeId',store_id,'revision',coalesce(revision,0)::text,
  'contactOnly',coalesce(contact_only,false),'phone',phone,'whatsapp',whatsapp);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.business_contact_json(store_id bigint,revision bigint,contact_only boolean,phone text,whatsapp text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.owner_store_business_contact(subject uuid,store_id bigint) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE v merchants.store_business_contact_versions%ROWTYPE;
BEGIN
 IF merchants.business_contact_owner(subject,store_id) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO v FROM merchants.store_business_contact_versions b
 WHERE b.store_id=owner_store_business_contact.store_id ORDER BY b.revision DESC LIMIT 1;
 RETURN merchants.business_contact_json(store_id,v.revision,v.contact_only,v.phone,v.whatsapp);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.owner_store_business_contact(subject uuid,store_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.owner_store_business_contact(subject uuid,store_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_business_contact(subject uuid,store_id bigint,request_key uuid,expected_revision bigint,contact_only boolean,phone text,whatsapp text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v merchants.store_business_contact_versions%ROWTYPE; current_revision bigint;
BEGIN
 actor:=merchants.business_contact_owner(subject,store_id);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected_revision IS NULL OR expected_revision NOT BETWEEN 0 AND 9007199254740990
  OR contact_only IS NULL OR (phone IS NOT NULL AND phone !~ '^[+][1-9][0-9]{7,14}$')
  OR (whatsapp IS NOT NULL AND whatsapp !~ '^[+][1-9][0-9]{7,14}$') THEN RETURN '400'::jsonb; END IF;
 -- Global request identity also fences attempts across Stores.
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.store-business-contact.request:'||request_key::text,0));
 PERFORM merchants.lock_store_business_contact(store_id);
 SELECT * INTO v FROM merchants.store_business_contact_versions b WHERE b.request_id=request_key;
 IF FOUND THEN
  IF (v.store_id,v.actor_id,v.revision,v.contact_only,v.phone,v.whatsapp)
   IS DISTINCT FROM (store_id,actor,expected_revision+1,contact_only,phone,whatsapp) THEN RETURN '409'::jsonb; END IF;
  RETURN merchants.business_contact_json(v.store_id,v.revision,v.contact_only,v.phone,v.whatsapp);
 END IF;
 SELECT coalesce(max(b.revision),0) INTO current_revision FROM merchants.store_business_contact_versions b
 WHERE b.store_id=set_store_business_contact.store_id;
 IF current_revision<>expected_revision THEN RETURN '409'::jsonb; END IF;
 INSERT INTO merchants.store_business_contact_versions(store_id,revision,request_id,actor_id,contact_only,phone,whatsapp)
 VALUES(store_id,current_revision+1,request_key,actor,contact_only,phone,whatsapp) RETURNING * INTO v;
 RETURN merchants.business_contact_json(v.store_id,v.revision,v.contact_only,v.phone,v.whatsapp);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_store_business_contact(subject uuid,store_id bigint,request_key uuid,expected_revision bigint,contact_only boolean,phone text,whatsapp text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_business_contact(subject uuid,store_id bigint,request_key uuid,expected_revision bigint,contact_only boolean,phone text,whatsapp text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.preserve_business_contact() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Published business contact history is immutable' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.preserve_business_contact() FROM PUBLIC;
