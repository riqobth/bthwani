-- +goose Up
CREATE TABLE merchants.store_ownership_transfers (
 request_id uuid PRIMARY KEY, store_id bigint NOT NULL REFERENCES merchants.stores(id),
 from_merchant_id bigint NOT NULL REFERENCES merchants.merchants(id),
 to_merchant_id bigint NOT NULL REFERENCES merchants.merchants(id),
 revision bigint NOT NULL CHECK(revision>0),
 actor_person_id bigint NOT NULL REFERENCES identity.people(id),
 evidence jsonb NOT NULL, reason text NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(store_id,revision), CHECK(from_merchant_id<>to_merchant_id)
);

-- +goose StatementBegin
CREATE FUNCTION merchants.detach_transferred_store(target_store bigint,old_merchant bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE grp uuid;
BEGIN
 SELECT group_id INTO grp FROM merchants.store_business_members
 WHERE store_id=target_store AND merchant_id=old_merchant;
 IF NOT FOUND THEN RETURN; END IF;
 INSERT INTO merchants.store_business_versions(merchant_id) VALUES(old_merchant) ON CONFLICT DO NOTHING;
 PERFORM 1 FROM merchants.store_business_versions WHERE merchant_id=old_merchant FOR UPDATE;
 DELETE FROM merchants.store_business_members WHERE store_id=target_store AND merchant_id=old_merchant;
 DELETE FROM merchants.store_business_groups g WHERE g.id=grp
  AND NOT EXISTS(SELECT FROM merchants.store_business_members m WHERE m.group_id=g.id);
 UPDATE merchants.store_business_versions SET revision=revision+1 WHERE merchant_id=old_merchant;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.detach_transferred_store(target_store bigint,old_merchant bigint) FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION merchants.store_ownership_receipt(t merchants.store_ownership_transfers) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT t.evidence || jsonb_build_object('requestId',t.request_id,'storeId',t.store_id,
  'fromMerchantId',t.from_merchant_id,'toMerchantId',t.to_merchant_id,'revision',t.revision::text,
  'actorPersonId',t.actor_person_id,'recordedAt',t.recorded_at,'reason',t.reason);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_ownership_receipt(t merchants.store_ownership_transfers) FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION merchants.operator_transfer_actor(subject uuid) RETURNS bigint
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT l.person_id FROM identity.identity_links l JOIN operators.operators o
 ON o.person_id=l.person_id AND o.state='active' WHERE l.provider_subject=subject FOR SHARE OF l,o;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.operator_transfer_actor(subject uuid) FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION merchants.store_ownership_status(subject uuid,target_store bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_id bigint; prior merchants.store_ownership_transfers%ROWTYPE; blockers text[]:=ARRAY[]::text[];
BEGIN
 IF merchants.operator_transfer_actor(subject) IS NULL THEN RETURN '403'::jsonb; END IF;
 SELECT o.merchant_id INTO owner_id FROM merchants.store_owners o
 JOIN merchants.published_stores s ON s.id=o.store_id WHERE o.store_id=target_store;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.merchants m JOIN identity.identity_links l ON l.person_id=m.person_id
  JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=target_store AND g.revoked_at IS NULL
  WHERE m.id=owner_id AND m.state='active') THEN blockers:=array_append(blockers,'current_owner_unavailable'); END IF;
 SELECT * INTO prior FROM merchants.store_ownership_transfers WHERE store_id=target_store ORDER BY revision DESC LIMIT 1;
 RETURN jsonb_build_object('storeId',target_store,'ownerMerchantId',owner_id,
  'revision',finance.store_ownership_generation(target_store)::text,'blockers',to_jsonb(blockers),
  'lastReceipt',CASE WHEN prior.request_id IS NULL THEN NULL ELSE merchants.store_ownership_receipt(prior) END);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_ownership_status(subject uuid,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.store_ownership_status(subject uuid,target_store bigint) TO scope_runtime;



-- +goose StatementBegin
CREATE FUNCTION merchants.store_ownership_receipt_read(subject uuid,target_store bigint,request_key uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE prior merchants.store_ownership_transfers%ROWTYPE;
BEGIN
 IF merchants.operator_transfer_actor(subject) IS NULL THEN RETURN '403'::jsonb; END IF;
 SELECT * INTO prior FROM merchants.store_ownership_transfers WHERE store_id=target_store AND request_id=request_key;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN merchants.store_ownership_receipt(prior);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_ownership_receipt_read(subject uuid,target_store bigint,request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.store_ownership_receipt_read(subject uuid,target_store bigint,request_key uuid) TO scope_runtime;



-- +goose StatementBegin
CREATE FUNCTION merchants.transfer_store_ownership(subject uuid,target_store bigint,request_key uuid, expected bigint,from_merchant bigint,to_merchant bigint,evidence jsonb,reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; owner_id bigint; old_person bigint; new_person bigint; gen bigint;
 prior merchants.store_ownership_transfers%ROWTYPE; k text;
BEGIN
 actor:=merchants.operator_transfer_actor(subject);
 IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
 IF target_store IS NULL OR target_store<1 OR request_key IS NULL
  OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected IS NULL OR expected<0 OR expected>=9007199254740991
  OR from_merchant IS NULL OR from_merchant<1 OR to_merchant IS NULL OR to_merchant<1 OR from_merchant=to_merchant
  OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 500 OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]'
  OR evidence IS NULL OR jsonb_typeof(evidence)<>'object' THEN RETURN '400'::jsonb; END IF;
 IF (SELECT count(*) FROM jsonb_object_keys(evidence))<>5 THEN RETURN '400'::jsonb; END IF;
 FOREACH k IN ARRAY ARRAY['fromVerificationRef','fromConsentRef','toVerificationRef','toConsentRef','obligationsReviewRef'] LOOP
  IF jsonb_typeof(evidence->k) IS DISTINCT FROM 'string' OR
   (evidence->>k) !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   OR evidence->>k='00000000-0000-0000-0000-000000000000' THEN RETURN '400'::jsonb; END IF;
 END LOOP;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.store-transfer:'||request_key::text,0));
 SELECT * INTO prior FROM merchants.store_ownership_transfers WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.store_id,prior.from_merchant_id,prior.to_merchant_id,prior.revision,prior.actor_person_id,prior.evidence,prior.reason)
   IS DISTINCT FROM (target_store,from_merchant,to_merchant,expected+1,actor,evidence,reason)
  THEN RETURN '409'::jsonb; END IF;
  RETURN merchants.store_ownership_receipt(prior);
 END IF;
 SELECT o.merchant_id INTO owner_id FROM merchants.store_owners o WHERE o.store_id=target_store FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 gen:=finance.store_ownership_generation(target_store);
 IF owner_id<>from_merchant OR gen<>expected THEN RETURN '409'::jsonb; END IF;
 PERFORM m.id FROM merchants.merchants m WHERE m.id IN(from_merchant,to_merchant) ORDER BY m.id FOR SHARE;
 SELECT m.person_id INTO old_person FROM merchants.merchants m
  JOIN identity.identity_links l ON l.person_id=m.person_id
  JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=target_store AND g.revoked_at IS NULL
  WHERE m.id=from_merchant AND m.state='active' FOR SHARE OF l,g;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 SELECT m.person_id INTO new_person FROM merchants.merchants m
  JOIN identity.identity_links l ON l.person_id=m.person_id
  WHERE m.id=to_merchant AND m.state='active' FOR SHARE OF l;
 IF NOT FOUND OR new_person=old_person OR NOT finance.transfer_owner_consent_allowed(target_store,new_person)
 THEN RETURN '409'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.store_transfer_proposals p
  JOIN merchants.store_transfer_consents f ON f.request_id=p.request_id AND f.merchant_id=p.from_merchant_id
  JOIN merchants.store_transfer_consents t ON t.request_id=p.request_id AND t.merchant_id=p.to_merchant_id
  JOIN merchants.merchants fm ON fm.id=f.merchant_id AND fm.person_id=f.person_id
  JOIN merchants.merchants tm ON tm.id=t.merchant_id AND tm.person_id=t.person_id
  WHERE p.request_id=request_key AND p.store_id=target_store AND p.revision=expected
   AND p.from_merchant_id=from_merchant AND p.to_merchant_id=to_merchant
   AND p.verified_by=actor AND p.reason=transfer_store_ownership.reason
   AND p.obligations_snapshot=finance.store_transfer_obligations(target_store,from_merchant)
   AND p.from_verification_ref::text=evidence->>'fromVerificationRef'
   AND p.to_verification_ref::text=evidence->>'toVerificationRef'
   AND p.obligations_review_ref::text=evidence->>'obligationsReviewRef'
   AND f.consent_ref::text=evidence->>'fromConsentRef' AND t.consent_ref::text=evidence->>'toConsentRef')
 THEN RETURN '409'::jsonb; END IF;
 PERFORM merchants.detach_transferred_store(target_store,from_merchant);
 PERFORM identity.transfer_store_access(target_store,old_person,new_person);
 UPDATE merchants.store_owners SET merchant_id=to_merchant WHERE store_id=target_store;
 PERFORM finance.advance_store_ownership_generation(target_store);
 INSERT INTO merchants.store_ownership_transfers(request_id,store_id,from_merchant_id,to_merchant_id,
  revision,actor_person_id,evidence,reason) VALUES(request_key,target_store,from_merchant,to_merchant,
  gen+1,actor,evidence,reason) RETURNING * INTO prior;
 RETURN merchants.store_ownership_receipt(prior);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.transfer_store_ownership(subject uuid,target_store bigint,request_key uuid, expected bigint,from_merchant bigint,to_merchant bigint,evidence jsonb,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.transfer_store_ownership(subject uuid,target_store bigint,request_key uuid, expected bigint,from_merchant bigint,to_merchant bigint,evidence jsonb,reason text) TO scope_runtime;
