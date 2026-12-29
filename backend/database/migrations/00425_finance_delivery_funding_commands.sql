-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION finance.lock_delivery_funding(target_store bigint,curr text) RETURNS void
 LANGUAGE sql VOLATILE SET search_path TO 'pg_catalog' AS $$
 SELECT pg_advisory_xact_lock(hashtextextended('bthwani.delivery-funding:'||target_store::text||':'||curr,0));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.lock_delivery_funding(target_store bigint,curr text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.delivery_funding_operator(subject uuid) RETURNS bigint
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT o.person_id FROM identity.identity_links l JOIN operators.operators o
 ON o.person_id=l.person_id AND o.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,o;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.delivery_funding_operator(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.delivery_funding_owner(subject uuid,target_store bigint) RETURNS bigint
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT m.person_id FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store FOR SHARE OF o,m,l,g;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.delivery_funding_owner(subject uuid,target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.propose_delivery_funding(subject uuid,target_store bigint,curr text,request_key uuid,previous uuid,sponsor_kind text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; prior finance.delivery_funding_versions%ROWTYPE; current_id uuid;
BEGIN
 actor:=finance.delivery_funding_operator(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target_store IS NULL OR target_store<1 OR curr IS NULL OR curr !~ '^[A-Z]{3}$'
  OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR sponsor_kind IS NULL OR sponsor_kind NOT IN ('platform','store') THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 -- Serialize request identities even when the same key is used for another scope.
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.delivery-funding.request:'||request_key::text,0));
 PERFORM finance.lock_delivery_funding(target_store,curr);
 SELECT * INTO prior FROM finance.delivery_funding_versions WHERE id=request_key;
 IF FOUND THEN
  IF (prior.store_id,prior.currency,prior.previous_version,prior.sponsor,prior.proposed_by)
   IS DISTINCT FROM (target_store,curr,previous,sponsor_kind,actor) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('versionId',prior.id);
 END IF;
 SELECT a.version_id INTO current_id FROM finance.delivery_funding_activations a
 JOIN finance.delivery_funding_versions v ON v.id=a.version_id
 WHERE v.store_id=target_store AND v.currency=curr ORDER BY a.id DESC LIMIT 1;
 IF current_id IS DISTINCT FROM previous THEN RETURN '409'::jsonb; END IF;
 INSERT INTO finance.delivery_funding_versions(id,store_id,currency,sponsor,previous_version,proposed_by)
 VALUES(request_key,target_store,curr,sponsor_kind,previous,actor);
 RETURN jsonb_build_object('versionId',request_key);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.propose_delivery_funding(subject uuid,target_store bigint,curr text,request_key uuid,previous uuid,sponsor_kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.propose_delivery_funding(subject uuid,target_store bigint,curr text,request_key uuid,previous uuid,sponsor_kind text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.consent_delivery_funding(subject uuid,target_store bigint,version uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v finance.delivery_funding_versions%ROWTYPE; c finance.delivery_funding_consents%ROWTYPE;
 current_id uuid;
BEGIN
 actor:=finance.delivery_funding_owner(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO v FROM finance.delivery_funding_versions WHERE id=version AND store_id=target_store;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM finance.lock_delivery_funding(target_store,v.currency);
 SELECT * INTO c FROM finance.delivery_funding_consents WHERE version_id=version;
 IF FOUND THEN
  IF c.person_id<>actor THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('evidenceRef',c.evidence_ref);
 END IF;
 SELECT a.version_id INTO current_id FROM finance.delivery_funding_activations a
 JOIN finance.delivery_funding_versions x ON x.id=a.version_id
 WHERE x.store_id=target_store AND x.currency=v.currency ORDER BY a.id DESC LIMIT 1;
 IF current_id IS DISTINCT FROM v.previous_version THEN RETURN '409'::jsonb; END IF;
 INSERT INTO finance.delivery_funding_consents(version_id,person_id) VALUES(version,actor) RETURNING * INTO c;
 RETURN jsonb_build_object('evidenceRef',c.evidence_ref);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.consent_delivery_funding(subject uuid,target_store bigint,version uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.consent_delivery_funding(subject uuid,target_store bigint,version uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.activate_delivery_funding(subject uuid,version uuid,request_key uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v finance.delivery_funding_versions%ROWTYPE; c finance.delivery_funding_consents%ROWTYPE;
 a finance.delivery_funding_activations%ROWTYPE; current_id uuid;
BEGIN
 actor:=finance.delivery_funding_operator(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO v FROM finance.delivery_funding_versions WHERE id=version;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.delivery-funding.activation:'||request_key::text,0));
 PERFORM finance.lock_delivery_funding(v.store_id,v.currency);
 SELECT * INTO a FROM finance.delivery_funding_activations WHERE request_id=request_key;
 IF FOUND THEN
  IF (a.version_id,a.person_id) IS DISTINCT FROM (version,actor) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('evidenceRef',a.evidence_ref);
 END IF;
 SELECT * INTO c FROM finance.delivery_funding_consents WHERE version_id=version;
 IF NOT FOUND OR actor=c.person_id THEN RETURN '409'::jsonb; END IF;
 -- Consent must still belong to the current authorized Store owner at activation.
 PERFORM 1 FROM merchants.store_owners o JOIN merchants.merchants m
 ON m.id=o.merchant_id AND m.state='active' AND m.person_id=c.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=v.store_id FOR SHARE OF o,m,g;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 SELECT x.version_id INTO current_id FROM finance.delivery_funding_activations x
 JOIN finance.delivery_funding_versions y ON y.id=x.version_id
 WHERE y.store_id=v.store_id AND y.currency=v.currency ORDER BY x.id DESC LIMIT 1;
 IF current_id IS DISTINCT FROM v.previous_version THEN RETURN '409'::jsonb; END IF;
 INSERT INTO finance.delivery_funding_activations(version_id,request_id,person_id)
 VALUES(version,request_key,actor) RETURNING * INTO a;
 RETURN jsonb_build_object('evidenceRef',a.evidence_ref);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.activate_delivery_funding(subject uuid,version uuid,request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.activate_delivery_funding(subject uuid,version uuid,request_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.delivery_funding_history(target_store bigint,curr text) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object(
  'storeId',target_store,'currency',curr,
  'currentVersion',(SELECT a.version_id FROM finance.delivery_funding_activations a
    JOIN finance.delivery_funding_versions v ON v.id=a.version_id
    WHERE v.store_id=target_store AND v.currency=curr ORDER BY a.id DESC LIMIT 1),
  'versions',coalesce((SELECT jsonb_agg(jsonb_build_object(
   'versionId',v.id,'previousVersion',v.previous_version,'sponsor',v.sponsor,'scope',v.scope,
   'consented',c.version_id IS NOT NULL,'activated',a.version_id IS NOT NULL
  ) ORDER BY v.recorded_at DESC,v.id DESC)
  FROM (SELECT * FROM finance.delivery_funding_versions
    WHERE store_id=target_store AND currency=curr ORDER BY recorded_at DESC,id DESC LIMIT 50) v
  LEFT JOIN finance.delivery_funding_consents c ON c.version_id=v.id
  LEFT JOIN finance.delivery_funding_activations a ON a.version_id=v.id),'[]'::jsonb));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.delivery_funding_history(target_store bigint,curr text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.operator_delivery_funding(subject uuid,target_store bigint,curr text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF finance.delivery_funding_operator(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 RETURN finance.delivery_funding_history(target_store,curr);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_delivery_funding(subject uuid,target_store bigint,curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_delivery_funding(subject uuid,target_store bigint,curr text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.owner_delivery_funding(subject uuid,target_store bigint,curr text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF finance.delivery_funding_owner(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN RETURN '400'::jsonb; END IF;
 RETURN finance.delivery_funding_history(target_store,curr);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.owner_delivery_funding(subject uuid,target_store bigint,curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.owner_delivery_funding(subject uuid,target_store bigint,curr text) TO scope_runtime;
