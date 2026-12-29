-- +goose Up
CREATE TABLE merchants.store_transfer_proposals (
 request_id uuid PRIMARY KEY, store_id bigint NOT NULL REFERENCES merchants.stores(id),
 revision bigint NOT NULL CHECK(revision>=0),
 from_merchant_id bigint NOT NULL REFERENCES merchants.merchants(id),
 to_merchant_id bigint NOT NULL REFERENCES merchants.merchants(id),
 from_verification_ref uuid NOT NULL, to_verification_ref uuid NOT NULL,
 obligations_review_ref uuid NOT NULL, obligations_snapshot jsonb NOT NULL, reason text NOT NULL,
 verified_by bigint NOT NULL REFERENCES identity.people(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(from_merchant_id<>to_merchant_id)
);
CREATE TABLE merchants.store_transfer_consents (
 request_id uuid NOT NULL REFERENCES merchants.store_transfer_proposals(request_id),
 person_id bigint NOT NULL REFERENCES identity.people(id),
 merchant_id bigint NOT NULL REFERENCES merchants.merchants(id),
 consent_ref uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(request_id,merchant_id)
);
-- +goose StatementBegin
CREATE FUNCTION merchants.transfer_proposal_json(p merchants.store_transfer_proposals) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('requestId',p.request_id,'storeId',p.store_id,'storeName',(SELECT name FROM merchants.published_stores WHERE id=p.store_id),'revision',p.revision::text,
  'fromMerchantId',p.from_merchant_id,'toMerchantId',p.to_merchant_id,
  'fromVerificationRef',p.from_verification_ref,'toVerificationRef',p.to_verification_ref,
  'obligationsReviewRef',p.obligations_review_ref,'reason',p.reason,
  'obligationsSnapshot',p.obligations_snapshot::text,'verifiedByPersonId',p.verified_by,'createdAt',p.created_at,
  'fromConsentRef',(SELECT consent_ref FROM merchants.store_transfer_consents WHERE request_id=p.request_id AND merchant_id=p.from_merchant_id),
  'toConsentRef',(SELECT consent_ref FROM merchants.store_transfer_consents WHERE request_id=p.request_id AND merchant_id=p.to_merchant_id));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.transfer_proposal_json(p merchants.store_transfer_proposals) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.propose_store_transfer(subject uuid,target_store bigint,request_key uuid,expected bigint,from_merchant bigint,to_merchant bigint,from_ref uuid,to_ref uuid,obligations_ref uuid,reason text,snapshot text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; owner_id bigint; p merchants.store_transfer_proposals%ROWTYPE; n integer;
BEGIN
 actor:=merchants.operator_transfer_actor(subject);
 IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected IS NULL OR expected<0 OR expected>=9007199254740991
  OR target_store IS NULL OR target_store<1 OR from_merchant IS NULL OR from_merchant<1
  OR to_merchant IS NULL OR to_merchant<1 OR from_merchant=to_merchant
  OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 500 OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]'
  OR from_ref IS NULL OR to_ref IS NULL OR obligations_ref IS NULL
  OR '00000000-0000-0000-0000-000000000000'::uuid IN (from_ref,to_ref,obligations_ref)
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.store-transfer:'||request_key::text,0));
 SELECT * INTO p FROM merchants.store_transfer_proposals WHERE request_id=request_key;
 IF FOUND THEN
  IF (p.store_id,p.revision,p.from_merchant_id,p.to_merchant_id,p.from_verification_ref,p.to_verification_ref,p.obligations_review_ref,p.reason,p.verified_by,p.obligations_snapshot::text)
   IS DISTINCT FROM (target_store,expected,from_merchant,to_merchant,from_ref,to_ref,obligations_ref,reason,actor,snapshot)
  THEN RETURN '409'::jsonb; END IF;
  RETURN merchants.transfer_proposal_json(p);
 END IF;
 SELECT merchant_id INTO owner_id FROM merchants.store_owners WHERE store_id=target_store FOR SHARE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF owner_id<>from_merchant OR finance.store_ownership_generation(target_store)<>expected
  THEN RETURN '409'::jsonb; END IF;
 PERFORM m.id FROM merchants.merchants m WHERE m.id IN(from_merchant,to_merchant) ORDER BY m.id FOR SHARE;
 SELECT count(*) INTO n FROM merchants.merchants m JOIN identity.identity_links l ON l.person_id=m.person_id
 WHERE m.id IN(from_merchant,to_merchant) AND m.state='active' AND m.person_id<>actor;
 IF n<>2 OR NOT EXISTS(SELECT FROM merchants.merchants m JOIN identity.store_access_grants g ON g.person_id=m.person_id
  WHERE m.id=from_merchant AND g.store_id=target_store AND g.revoked_at IS NULL)
  OR NOT finance.transfer_owner_consent_allowed(target_store,(SELECT person_id FROM merchants.merchants WHERE id=to_merchant))
 THEN RETURN '409'::jsonb; END IF;
 IF snapshot IS NULL OR snapshot IS DISTINCT FROM finance.store_transfer_obligations(target_store,from_merchant)::text
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO merchants.store_transfer_proposals(request_id,store_id,revision,from_merchant_id,to_merchant_id,
  from_verification_ref,to_verification_ref,obligations_review_ref,reason,verified_by,obligations_snapshot)
 VALUES(request_key,target_store,expected,from_merchant,to_merchant,from_ref,to_ref,obligations_ref,reason,actor,snapshot::jsonb)
 RETURNING * INTO p;
 RETURN merchants.transfer_proposal_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.propose_store_transfer(subject uuid,target_store bigint,request_key uuid,expected bigint,from_merchant bigint,to_merchant bigint,from_ref uuid,to_ref uuid,obligations_ref uuid,reason text,snapshot text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.propose_store_transfer(subject uuid,target_store bigint,request_key uuid,expected bigint,from_merchant bigint,to_merchant bigint,from_ref uuid,to_ref uuid,obligations_ref uuid,reason text,snapshot text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.transfer_obligations_preview(subject uuid,target_store bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_id bigint; snapshot jsonb;
BEGIN
 IF merchants.operator_transfer_actor(subject) IS NULL THEN RETURN '403'::jsonb; END IF;
 SELECT merchant_id INTO owner_id FROM merchants.store_owners WHERE store_id=target_store FOR SHARE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 snapshot:=finance.store_transfer_obligations(target_store,owner_id);
 RETURN jsonb_build_object('storeId',target_store,'revision',finance.store_ownership_generation(target_store)::text,
  'obligationsSnapshot',snapshot::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.transfer_obligations_preview(subject uuid,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.transfer_obligations_preview(subject uuid,target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.operator_transfer_proposal(subject uuid,target_store bigint,request_key uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE p merchants.store_transfer_proposals%ROWTYPE;
BEGIN
 IF merchants.operator_transfer_actor(subject) IS NULL THEN RETURN '403'::jsonb; END IF;
 SELECT * INTO p FROM merchants.store_transfer_proposals WHERE request_id=request_key AND store_id=target_store;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN merchants.transfer_proposal_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.operator_transfer_proposal(subject uuid,target_store bigint,request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.operator_transfer_proposal(subject uuid,target_store bigint,request_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.merchant_transfer_proposal(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; p merchants.store_transfer_proposals%ROWTYPE;
BEGIN
 SELECT m.id INTO actor FROM identity.identity_links l JOIN merchants.merchants m
 ON m.person_id=l.person_id AND m.state='active' WHERE l.provider_subject=subject;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT t.* INTO p FROM merchants.store_transfer_proposals t
 JOIN merchants.store_owners o ON o.store_id=t.store_id AND o.merchant_id=t.from_merchant_id
 WHERE actor IN(t.from_merchant_id,t.to_merchant_id)
  AND (actor<>t.from_merchant_id OR EXISTS(SELECT FROM identity.store_access_grants g
  JOIN merchants.merchants m ON m.person_id=g.person_id WHERE m.id=actor AND g.store_id=t.store_id AND g.revoked_at IS NULL))
  AND t.revision=finance.store_ownership_generation(t.store_id)
  AND NOT EXISTS(SELECT FROM merchants.store_ownership_transfers x WHERE x.request_id=t.request_id)
 ORDER BY EXISTS(SELECT FROM merchants.store_transfer_consents c WHERE c.request_id=t.request_id AND c.merchant_id=actor),
 t.created_at DESC,t.request_id LIMIT 1;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN merchants.transfer_proposal_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.merchant_transfer_proposal(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.merchant_transfer_proposal(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.consent_store_transfer(subject uuid,request_key uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; merchant bigint; p merchants.store_transfer_proposals%ROWTYPE;
BEGIN
 SELECT l.person_id,m.id INTO actor,merchant FROM identity.identity_links l JOIN merchants.merchants m
 ON m.person_id=l.person_id AND m.state='active' WHERE l.provider_subject=subject FOR SHARE OF l,m;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.store-transfer:'||request_key::text,0));
 SELECT * INTO p FROM merchants.store_transfer_proposals WHERE request_id=request_key;
 IF NOT FOUND OR merchant NOT IN(p.from_merchant_id,p.to_merchant_id) THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM merchants.store_owners WHERE store_id=p.store_id AND merchant_id=p.from_merchant_id FOR SHARE;
 IF NOT FOUND OR finance.store_ownership_generation(p.store_id)<>p.revision
  THEN RETURN '409'::jsonb; END IF;
 IF merchant=p.from_merchant_id AND NOT EXISTS(SELECT FROM identity.store_access_grants
  WHERE store_id=p.store_id AND person_id=actor AND revoked_at IS NULL) THEN RETURN '404'::jsonb; END IF;
 INSERT INTO merchants.store_transfer_consents(request_id,person_id,merchant_id) VALUES(request_key,actor,merchant)
 ON CONFLICT(request_id,merchant_id) DO NOTHING;
 RETURN merchants.transfer_proposal_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.consent_store_transfer(subject uuid,request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.consent_store_transfer(subject uuid,request_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.require_transfer_evidence() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NOT EXISTS(SELECT FROM merchants.store_transfer_proposals p
  JOIN merchants.store_transfer_consents f ON f.request_id=p.request_id AND f.merchant_id=p.from_merchant_id
  JOIN merchants.store_transfer_consents t ON t.request_id=p.request_id AND t.merchant_id=p.to_merchant_id
  JOIN merchants.merchants fm ON fm.id=f.merchant_id AND fm.person_id=f.person_id
  JOIN merchants.merchants tm ON tm.id=t.merchant_id AND tm.person_id=t.person_id
  WHERE p.request_id=NEW.request_id AND p.store_id=NEW.store_id AND p.revision=NEW.revision-1
   AND p.from_merchant_id=NEW.from_merchant_id AND p.to_merchant_id=NEW.to_merchant_id
   AND p.verified_by=NEW.actor_person_id AND p.reason=NEW.reason
   AND p.from_verification_ref::text=NEW.evidence->>'fromVerificationRef'
   AND p.to_verification_ref::text=NEW.evidence->>'toVerificationRef'
   AND p.obligations_review_ref::text=NEW.evidence->>'obligationsReviewRef'
   AND f.consent_ref::text=NEW.evidence->>'fromConsentRef'
   AND t.consent_ref::text=NEW.evidence->>'toConsentRef')
 THEN RAISE EXCEPTION 'Verified proposal and both authenticated consents required' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.require_transfer_evidence() FROM PUBLIC;
