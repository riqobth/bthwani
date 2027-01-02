-- +goose Up
DROP TRIGGER IF EXISTS require_transfer_evidence ON merchants.store_ownership_transfers;
DROP FUNCTION IF EXISTS merchants.require_transfer_evidence();

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.store_ownership_receipt(t merchants.store_ownership_transfers) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('fromVerificationRef',NULL,'fromConsentRef',NULL,'toVerificationRef',NULL,
  'toConsentRef',NULL,'obligationsReviewRef',NULL) || t.evidence || jsonb_build_object('requestId',t.request_id,
  'storeId',t.store_id,'fromMerchantId',t.from_merchant_id,'toMerchantId',t.to_merchant_id,
  'revision',t.revision::text,'actorPersonId',t.actor_person_id,'recordedAt',t.recorded_at,'reason',t.reason);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_ownership_receipt(t merchants.store_ownership_transfers) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.transfer_store_ownership(subject uuid,target_store bigint,request_key uuid, expected bigint,from_merchant bigint,to_merchant bigint,evidence jsonb,reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; owner_id bigint; old_person bigint; new_person bigint; gen bigint;
 prior merchants.store_ownership_transfers%ROWTYPE;
BEGIN
 actor:=merchants.operator_transfer_actor(subject);
 IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
 IF target_store IS NULL OR target_store<1 OR request_key IS NULL
  OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected IS NULL OR expected<0 OR expected>=9007199254740991
  OR from_merchant IS NULL OR from_merchant<1 OR to_merchant IS NULL OR to_merchant<1 OR from_merchant=to_merchant
  OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 500 OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]'
  OR evidence IS NULL OR jsonb_typeof(evidence)<>'object'
  OR jsonb_typeof(evidence->'operatorConfirmed') IS DISTINCT FROM 'boolean'
  OR evidence->>'operatorConfirmed' IS DISTINCT FROM 'true'
  OR jsonb_typeof(evidence->'obligationsSnapshot') IS DISTINCT FROM 'string'
 THEN RETURN '400'::jsonb; END IF;
 IF (SELECT count(*) FROM jsonb_object_keys(evidence))<>2 THEN RETURN '400'::jsonb; END IF;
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
 IF evidence->>'obligationsSnapshot' IS DISTINCT FROM finance.store_transfer_obligations(target_store,from_merchant)::text
 THEN RETURN '409'::jsonb; END IF;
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

DROP FUNCTION IF EXISTS merchants.propose_store_transfer(uuid,bigint,uuid,bigint,bigint,bigint,uuid,uuid,uuid,text,text);
DROP FUNCTION IF EXISTS merchants.operator_transfer_proposal(uuid,bigint,uuid);
DROP FUNCTION IF EXISTS merchants.merchant_transfer_proposal(uuid);
DROP FUNCTION IF EXISTS merchants.consent_store_transfer(uuid,uuid);
DROP FUNCTION IF EXISTS merchants.transfer_proposal_json(merchants.store_transfer_proposals);
DROP TABLE IF EXISTS merchants.store_transfer_consents;
DROP TABLE IF EXISTS merchants.store_transfer_proposals;
