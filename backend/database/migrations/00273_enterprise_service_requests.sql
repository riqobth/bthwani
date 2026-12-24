-- +goose Up
-- Service policies and requests have no default offerings or commercial terms.
CREATE TABLE logistics.service_policy_versions (
 code text NOT NULL CHECK(code ~ '^[a-z][a-z0-9_]{1,47}$'),
 revision bigint NOT NULL CHECK(revision>0),
 name text NOT NULL CHECK(char_length(name) BETWEEN 1 AND 120),
 active boolean NOT NULL, requires_locations boolean NOT NULL,
 required_document_kinds text[] NOT NULL,
 quote_terms text NOT NULL CHECK(char_length(quote_terms) BETWEEN 1 AND 1000),
 cancellation_terms text NOT NULL CHECK(char_length(cancellation_terms) BETWEEN 1 AND 1000),
 created_by bigint NOT NULL REFERENCES identity.people(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(code,revision)
);
CREATE TABLE logistics.service_requests (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 customer_person_id bigint NOT NULL REFERENCES identity.people(id),
 request_key uuid NOT NULL,
 policy_code text NOT NULL, policy_revision bigint NOT NULL,
 description text NOT NULL CHECK(char_length(description) BETWEEN 1 AND 1000),
 pickup_address text, pickup_latitude double precision, pickup_longitude double precision,
 dropoff_address text, dropoff_latitude double precision, dropoff_longitude double precision,
 status text NOT NULL DEFAULT 'requested' CHECK(status IN ('requested','quoted','accepted','cancelled')),
 revision bigint NOT NULL DEFAULT 1 CHECK(revision>0),
 quote_revision bigint, accepted_quote_revision bigint, cancelled_from_revision bigint,
 accepted_at timestamptz, created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(policy_code,policy_revision) REFERENCES logistics.service_policy_versions(code,revision),
 UNIQUE(customer_person_id,request_key),
 CHECK((pickup_address IS NULL AND pickup_latitude IS NULL AND pickup_longitude IS NULL
    AND dropoff_address IS NULL AND dropoff_latitude IS NULL AND dropoff_longitude IS NULL)
   OR (pickup_address IS NOT NULL AND dropoff_address IS NOT NULL
    AND char_length(pickup_address) BETWEEN 1 AND 240 AND char_length(dropoff_address) BETWEEN 1 AND 240
    AND pickup_latitude BETWEEN -90 AND 90 AND pickup_longitude BETWEEN -180 AND 180
    AND dropoff_latitude BETWEEN -90 AND 90 AND dropoff_longitude BETWEEN -180 AND 180
    AND pickup_latitude IS NOT NULL AND pickup_longitude IS NOT NULL
    AND dropoff_latitude IS NOT NULL AND dropoff_longitude IS NOT NULL)),
 CHECK((status='accepted')=(accepted_quote_revision IS NOT NULL AND accepted_at IS NOT NULL)),
 CHECK((status='cancelled')=(cancelled_from_revision IS NOT NULL)),
 CHECK(status NOT IN ('quoted','accepted') OR quote_revision IS NOT NULL)
);
CREATE INDEX service_requests_customer_page ON logistics.service_requests(customer_person_id,id DESC);
CREATE TABLE logistics.service_documents (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 request_id bigint NOT NULL REFERENCES logistics.service_requests(id),
 upload_key uuid NOT NULL, kind text NOT NULL CHECK(kind ~ '^[a-z][a-z0-9_]{1,47}$'),
 request_revision bigint NOT NULL CHECK(request_revision>0),
 content bytea NOT NULL CHECK(octet_length(content) BETWEEN 12 AND 1048576
  AND substring(content from 1 for 5)=decode('255044462d','hex')
  AND position(decode('2525454f46','hex') in substring(content from greatest(1,octet_length(content)-1023)))>0),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(request_id,upload_key)
);
CREATE INDEX service_documents_latest ON logistics.service_documents(request_id,kind,id DESC);
CREATE INDEX service_documents_upload_window ON logistics.service_documents(request_id,created_at DESC);
CREATE TABLE logistics.service_quotes (
 request_id bigint NOT NULL REFERENCES logistics.service_requests(id),
 revision bigint NOT NULL CHECK(revision>0), quote_key uuid NOT NULL,
 amount_minor bigint NOT NULL CHECK(amount_minor BETWEEN 0 AND 9007199254740991),
 currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 scope text NOT NULL CHECK(char_length(scope) BETWEEN 1 AND 1000),
 expires_at timestamptz NOT NULL,
 document_ids bigint[] NOT NULL,
 operator_person_id bigint NOT NULL REFERENCES identity.people(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(request_id,revision), UNIQUE(request_id,quote_key)
);
REVOKE ALL ON logistics.service_policy_versions,logistics.service_requests,
 logistics.service_documents,logistics.service_quotes FROM PUBLIC,scope_runtime;

-- Text accepted by the database must also be readable by the application.
-- Reject replacement characters introduced by malformed JSON Unicode.
-- +goose StatementBegin
CREATE FUNCTION logistics.valid_service_text(value text,max_length integer) RETURNS boolean
LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
 SELECT coalesce(value=btrim(value) AND char_length(value) BETWEEN 1 AND max_length
   AND value !~ '[[:cntrl:]]' AND strpos(value,chr(65533))=0,false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.valid_service_text(text,integer) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.service_operator(subject uuid) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint;
BEGIN
 SELECT o.person_id INTO actor FROM operators.operators o
 JOIN identity.identity_links l ON l.person_id=o.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF o,l;
 RETURN actor;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.service_policy_json(p logistics.service_policy_versions) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('code',p.code,'revision',p.revision,'name',p.name,'active',p.active,
 'requiresLocations',p.requires_locations,'requiredDocumentKinds',p.required_document_kinds,
 'quoteTerms',p.quote_terms,'cancellationTerms',p.cancellation_terms);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.save_service_policy(subject uuid,code_value text,expected bigint,name_value text,
 enabled boolean,locations boolean,kinds text[],quote_text text,cancel_text text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE p logistics.service_policy_versions; k text; actor bigint;
BEGIN
 actor:=logistics.service_operator(subject);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF code_value IS NULL OR code_value !~ '^[a-z][a-z0-9_]{1,47}$'
 OR expected IS NULL OR expected<0 OR expected>=9007199254740991
 OR NOT logistics.valid_service_text(name_value,120) OR enabled IS NULL OR locations IS NULL
 OR kinds IS NULL OR cardinality(kinds)>8
 OR NOT logistics.valid_service_text(quote_text,1000) OR NOT logistics.valid_service_text(cancel_text,1000) THEN
  RAISE EXCEPTION 'invalid service policy' USING ERRCODE='22023';
 END IF;
 FOREACH k IN ARRAY kinds LOOP
  IF k IS NULL OR k !~ '^[a-z][a-z0-9_]{1,47}$' THEN
   RAISE EXCEPTION 'invalid document kind' USING ERRCODE='22023';
  END IF;
 END LOOP;
 IF (SELECT count(DISTINCT value) FROM unnest(kinds) value)<>cardinality(kinds) THEN
  RAISE EXCEPTION 'duplicate document kind' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(81091,hashtext(code_value));
 SELECT * INTO p FROM logistics.service_policy_versions WHERE code=code_value ORDER BY revision DESC LIMIT 1;
 IF FOUND THEN
  IF p.revision=expected+1 AND
    (p.name,p.active,p.requires_locations,p.required_document_kinds,p.quote_terms,p.cancellation_terms)
    IS NOT DISTINCT FROM (name_value,enabled,locations,kinds,quote_text,cancel_text) THEN
   RETURN logistics.service_policy_json(p);
  END IF;
  IF p.revision<>expected THEN RAISE EXCEPTION 'service policy changed' USING ERRCODE='40001'; END IF;
 ELSE
  IF expected<>0 THEN RAISE EXCEPTION 'service policy changed' USING ERRCODE='40001'; END IF;
 END IF;
 INSERT INTO logistics.service_policy_versions(code,revision,name,active,requires_locations,
  required_document_kinds,quote_terms,cancellation_terms,created_by)
 VALUES(code_value,expected+1,name_value,enabled,locations,kinds,quote_text,cancel_text,actor) RETURNING * INTO p;
 RETURN logistics.service_policy_json(p);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.list_service_policies(subject uuid,operator_view boolean,after_code text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF after_code IS NOT NULL AND after_code !~ '^[a-z][a-z0-9_]{1,47}$' THEN
  RAISE EXCEPTION 'invalid service policy page' USING ERRCODE='22023';
 END IF;
 IF operator_view IS NULL OR NOT EXISTS(SELECT 1 FROM identity.identity_links WHERE provider_subject=subject)
 OR (operator_view AND logistics.service_operator(subject) IS NULL) THEN RETURN NULL; END IF;
 -- Choose each latest revision before filtering by activity and cursor.
 -- The C collation matches the ASCII ordering of policy codes on clients.
 SELECT jsonb_build_object('items',coalesce(jsonb_agg(logistics.service_policy_json(x.p)
  ORDER BY (x.p).code COLLATE "C") FILTER(WHERE x.n<=50),'[]'::jsonb),'more',count(*)>50)
 INTO result FROM (
  SELECT p::logistics.service_policy_versions AS p,row_number() OVER(ORDER BY p.code COLLATE "C") AS n
  FROM (SELECT DISTINCT ON(s.code COLLATE "C") s.* FROM logistics.service_policy_versions s
        ORDER BY s.code COLLATE "C",s.revision DESC) p
  WHERE (operator_view OR p.active) AND (after_code IS NULL OR p.code COLLATE "C">after_code COLLATE "C")
  ORDER BY p.code COLLATE "C" LIMIT 51
 ) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.service_request_json(r logistics.service_requests) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object(
 'id',r.id,'customerPersonId',r.customer_person_id,'revision',r.revision,'status',r.status,
 'description',r.description,'pickupAddress',r.pickup_address,'pickupLatitude',r.pickup_latitude,
 'pickupLongitude',r.pickup_longitude,'dropoffAddress',r.dropoff_address,
 'dropoffLatitude',r.dropoff_latitude,'dropoffLongitude',r.dropoff_longitude,
 'policy',(SELECT logistics.service_policy_json(p) FROM logistics.service_policy_versions p
           WHERE p.code=r.policy_code AND p.revision=r.policy_revision),
 'documents',coalesce((SELECT jsonb_agg(jsonb_build_object('id',d.id,'kind',d.kind,'createdAt',d.created_at) ORDER BY d.kind)
  FROM (SELECT DISTINCT ON(kind) id,kind,created_at FROM logistics.service_documents
        WHERE request_id=r.id ORDER BY kind,id DESC) d),'[]'::jsonb),
 'quote',(SELECT jsonb_build_object('revision',q.revision,'amountMinor',q.amount_minor,'currency',q.currency,
   'scope',q.scope,'expiresAt',q.expires_at,'createdAt',q.created_at)
  FROM logistics.service_quotes q WHERE q.request_id=r.id AND q.revision=r.quote_revision),
 'acceptedQuoteRevision',r.accepted_quote_revision,'acceptedAt',r.accepted_at,
 'createdAt',r.created_at,'updatedAt',r.updated_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.create_service_request(subject uuid,request_key uuid,policy_code_value text,
 policy_revision_value bigint,description_value text,p_address text,p_lat double precision,p_lng double precision,
 d_address text,d_lat double precision,d_lng double precision) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; p logistics.service_policy_versions; r logistics.service_requests;
 no_locations boolean; full_locations boolean;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 OR policy_code_value IS NULL OR policy_code_value !~ '^[a-z][a-z0-9_]{1,47}$'
 OR policy_revision_value IS NULL OR policy_revision_value<1
 OR NOT logistics.valid_service_text(description_value,1000) THEN
  RAISE EXCEPTION 'invalid service request' USING ERRCODE='22023';
 END IF;
 no_locations:=p_address IS NULL AND p_lat IS NULL AND p_lng IS NULL AND d_address IS NULL AND d_lat IS NULL AND d_lng IS NULL;
 full_locations:=p_address IS NOT NULL AND d_address IS NOT NULL AND p_lat IS NOT NULL AND p_lng IS NOT NULL
  AND d_lat IS NOT NULL AND d_lng IS NOT NULL AND logistics.valid_service_text(p_address,240)
  AND logistics.valid_service_text(d_address,240)
  AND p_lat BETWEEN -90 AND 90 AND p_lng BETWEEN -180 AND 180 AND d_lat BETWEEN -90 AND 90 AND d_lng BETWEEN -180 AND 180;
 IF NOT (no_locations OR coalesce(full_locations,false)) THEN
  RAISE EXCEPTION 'invalid service locations' USING ERRCODE='22023';
 END IF;
 -- Serialize all uses of one customer request key, including different policy codes.
 PERFORM pg_advisory_xact_lock(81092,hashtext(actor::text||':'||request_key::text));
 SELECT * INTO r FROM logistics.service_requests WHERE customer_person_id=actor AND service_requests.request_key=create_service_request.request_key;
 IF FOUND THEN
  IF (r.policy_code,r.policy_revision,r.description,r.pickup_address,r.pickup_latitude,r.pickup_longitude,
      r.dropoff_address,r.dropoff_latitude,r.dropoff_longitude) IS DISTINCT FROM
     (policy_code_value,policy_revision_value,description_value,p_address,p_lat,p_lng,d_address,d_lat,d_lng) THEN
   RAISE EXCEPTION 'service request key reused' USING ERRCODE='23505';
  END IF;
  RETURN logistics.service_request_json(r);
 END IF;
 PERFORM pg_advisory_xact_lock(81091,hashtext(policy_code_value));
 SELECT * INTO p FROM logistics.service_policy_versions WHERE code=policy_code_value ORDER BY revision DESC LIMIT 1;
 IF NOT FOUND OR NOT p.active OR p.revision<>policy_revision_value THEN
  RAISE EXCEPTION 'service policy changed or unavailable' USING ERRCODE='40001';
 END IF;
 IF p.requires_locations AND no_locations THEN RAISE EXCEPTION 'locations required' USING ERRCODE='22023'; END IF;
 INSERT INTO logistics.service_requests(customer_person_id,request_key,policy_code,policy_revision,description,
  pickup_address,pickup_latitude,pickup_longitude,dropoff_address,dropoff_latitude,dropoff_longitude)
 VALUES(actor,request_key,policy_code_value,policy_revision_value,description_value,p_address,p_lat,p_lng,d_address,d_lat,d_lng)
 RETURNING * INTO r;
 RETURN logistics.service_request_json(r);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.service_request_for_actor(subject uuid,target bigint,operator_view boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 IF operator_view IS NULL THEN RETURN NULL; END IF;
 IF operator_view THEN
  IF logistics.service_operator(subject) IS NULL THEN RETURN NULL; END IF;
  SELECT logistics.service_request_json(s) INTO result FROM logistics.service_requests s WHERE s.id=target;
 ELSE
  SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
  SELECT logistics.service_request_json(s) INTO result FROM logistics.service_requests s WHERE s.id=target AND s.customer_person_id=actor;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.service_request_for_customer_key(subject uuid,request_key_value uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 IF request_key_value IS NULL OR request_key_value='00000000-0000-0000-0000-000000000000'::uuid THEN
  RAISE EXCEPTION 'invalid service request key' USING ERRCODE='22023';
 END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT logistics.service_request_json(s) INTO result FROM logistics.service_requests s
  WHERE s.customer_person_id=actor AND s.request_key=request_key_value;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.list_service_requests(subject uuid,operator_view boolean,before_id bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 IF operator_view IS NULL OR (before_id IS NOT NULL AND before_id<1) THEN
  RAISE EXCEPTION 'invalid service page' USING ERRCODE='22023';
 END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL OR (operator_view AND logistics.service_operator(subject) IS NULL) THEN RETURN NULL; END IF;
 SELECT jsonb_build_object('items',coalesce(jsonb_agg(logistics.service_request_json(x.s) ORDER BY (x.s).id DESC)
  FILTER(WHERE n<=50),'[]'::jsonb),'more',count(*)>50) INTO result
 FROM (SELECT s, row_number() OVER(ORDER BY s.id DESC) n FROM logistics.service_requests s
  WHERE (operator_view OR s.customer_person_id=actor) AND (before_id IS NULL OR s.id<before_id)
  ORDER BY s.id DESC LIMIT 51) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.upload_service_document(subject uuid,target bigint,expected bigint,upload_key uuid,
 kind_value text,content_value bytea) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; r logistics.service_requests; d logistics.service_documents; p logistics.service_policy_versions;
 upload_time timestamptz;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF upload_key IS NULL OR upload_key='00000000-0000-0000-0000-000000000000'::uuid
 OR expected IS NULL OR expected NOT BETWEEN 1 AND 9007199254740990
 OR kind_value IS NULL OR kind_value !~ '^[a-z][a-z0-9_]{1,47}$'
 OR content_value IS NULL OR octet_length(content_value) NOT BETWEEN 12 AND 1048576
 OR substring(content_value from 1 for 5)<>decode('255044462d','hex')
 OR position(decode('2525454f46','hex') in substring(content_value from greatest(1,octet_length(content_value)-1023)))=0 THEN
  RAISE EXCEPTION 'invalid service document' USING ERRCODE='22023';
 END IF;
 -- Serialize uploads for the same customer across requests. The row lock below
 -- also serializes uploads against quote, acceptance and cancellation.
 PERFORM pg_advisory_xact_lock(81093,hashtext(actor::text));
 SELECT * INTO r FROM logistics.service_requests WHERE id=target AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO d FROM logistics.service_documents WHERE request_id=target AND service_documents.upload_key=upload_service_document.upload_key;
 IF FOUND THEN
  IF d.kind<>kind_value OR d.content<>content_value OR d.request_revision IS DISTINCT FROM expected THEN
   RAISE EXCEPTION 'document key reused' USING ERRCODE='23505'; END IF;
  RETURN logistics.service_request_json(r);
 END IF;
 IF expected IS NULL OR expected<>r.revision OR r.status NOT IN ('requested','quoted') THEN
  RAISE EXCEPTION 'service request changed' USING ERRCODE='40001';
 END IF;
 SELECT * INTO p FROM logistics.service_policy_versions WHERE code=r.policy_code AND revision=r.policy_revision;
 IF NOT kind_value=ANY(p.required_document_kinds) THEN RAISE EXCEPTION 'document not requested' USING ERRCODE='22023'; END IF;
 -- An identical replay above never consumes a slot. These are technical
 -- resource limits, and existing private documents remain intact.
 IF (SELECT count(*) FROM logistics.service_documents WHERE request_id=target)>=32 THEN
  RAISE EXCEPTION 'service request upload limit reached' USING ERRCODE='40001';
 END IF;
 upload_time:=clock_timestamp();
 IF (SELECT count(*) FROM logistics.service_documents doc JOIN logistics.service_requests req ON req.id=doc.request_id
     WHERE req.customer_person_id=actor AND doc.created_at>upload_time-interval '1 hour')>=32 THEN
  RAISE EXCEPTION 'customer service upload rate exceeded' USING ERRCODE='P0429';
 END IF;
 INSERT INTO logistics.service_documents(request_id,upload_key,kind,request_revision,content,created_at)
 VALUES(target,upload_key,kind_value,expected,content_value,upload_time);
 UPDATE logistics.service_requests SET status='requested',quote_revision=NULL,revision=revision+1,updated_at=clock_timestamp()
 WHERE id=target RETURNING * INTO r;
 RETURN logistics.service_request_json(r);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.quote_service_request(subject uuid,target bigint,expected bigint,quote_key uuid,
 amount bigint,currency_value text,scope_value text,expiry timestamptz) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; r logistics.service_requests; p logistics.service_policy_versions;
 q logistics.service_quotes; doc_ids bigint[]; present_kinds text[];
BEGIN
 actor:=logistics.service_operator(subject);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF quote_key IS NULL OR quote_key='00000000-0000-0000-0000-000000000000'::uuid
 OR expected IS NULL OR expected NOT BETWEEN 1 AND 9007199254740990
 OR amount IS NULL OR amount NOT BETWEEN 0 AND 9007199254740991 OR currency_value IS NULL OR currency_value !~ '^[A-Z]{3}$'
 OR NOT logistics.valid_service_text(scope_value,1000) OR expiry IS NULL THEN RAISE EXCEPTION 'invalid service quote' USING ERRCODE='22023'; END IF;
 SELECT * INTO r FROM logistics.service_requests WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO q FROM logistics.service_quotes WHERE request_id=target AND service_quotes.quote_key=quote_service_request.quote_key;
 IF FOUND THEN
  IF (q.amount_minor,q.currency,q.scope,q.expires_at,q.operator_person_id,q.revision) IS DISTINCT FROM
    (amount,currency_value,scope_value,expiry,actor,expected+1) THEN RAISE EXCEPTION 'quote key reused' USING ERRCODE='23505'; END IF;
  IF r.quote_revision<>q.revision OR r.quote_revision IS NULL THEN RAISE EXCEPTION 'quote superseded' USING ERRCODE='40001'; END IF;
  RETURN logistics.service_request_json(r);
 END IF;
 IF expected IS NULL OR expected<>r.revision OR r.status NOT IN ('requested','quoted') OR expiry<=clock_timestamp() THEN
  RAISE EXCEPTION 'service request or quote changed' USING ERRCODE='40001';
 END IF;
 SELECT * INTO p FROM logistics.service_policy_versions WHERE code=r.policy_code AND revision=r.policy_revision;
 SELECT coalesce(array_agg(d.id ORDER BY d.kind),'{}'::bigint[]),coalesce(array_agg(d.kind ORDER BY d.kind),'{}'::text[])
 INTO doc_ids,present_kinds FROM
  (SELECT DISTINCT ON(kind) id,kind FROM logistics.service_documents WHERE request_id=target ORDER BY kind,id DESC) d;
 IF NOT p.required_document_kinds <@ present_kinds THEN RAISE EXCEPTION 'required documents missing' USING ERRCODE='40001'; END IF;
 INSERT INTO logistics.service_quotes(request_id,revision,quote_key,amount_minor,currency,scope,expires_at,document_ids,operator_person_id)
 VALUES(target,r.revision+1,quote_key,amount,currency_value,scope_value,expiry,doc_ids,actor);
 UPDATE logistics.service_requests SET status='quoted',revision=revision+1,quote_revision=revision+1,updated_at=clock_timestamp()
 WHERE id=target RETURNING * INTO r;
 RETURN logistics.service_request_json(r);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.accept_service_quote(subject uuid,target bigint,expected bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; r logistics.service_requests; q logistics.service_quotes;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO r FROM logistics.service_requests WHERE id=target AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF expected IS NULL OR expected<1 THEN RAISE EXCEPTION 'invalid quote revision' USING ERRCODE='22023'; END IF;
 IF r.status='accepted' AND r.accepted_quote_revision=expected THEN RETURN logistics.service_request_json(r); END IF;
 SELECT * INTO q FROM logistics.service_quotes WHERE request_id=target AND revision=expected;
 IF r.status<>'quoted' OR r.revision<>expected OR r.quote_revision<>expected OR q.revision IS NULL OR q.expires_at<=clock_timestamp() THEN
  RAISE EXCEPTION 'service quote changed or expired' USING ERRCODE='40001';
 END IF;
 UPDATE logistics.service_requests SET status='accepted',accepted_quote_revision=expected,accepted_at=clock_timestamp(),
 revision=revision+1,updated_at=clock_timestamp() WHERE id=target RETURNING * INTO r;
 RETURN logistics.service_request_json(r);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.cancel_service_request(subject uuid,target bigint,expected bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; r logistics.service_requests;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO r FROM logistics.service_requests WHERE id=target AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF expected IS NULL OR expected<1 THEN RAISE EXCEPTION 'invalid revision' USING ERRCODE='22023'; END IF;
 IF r.status='cancelled' AND r.cancelled_from_revision=expected THEN RETURN logistics.service_request_json(r); END IF;
 -- An accepted commitment needs separately authorized cancellation/financial rules.
 IF r.revision<>expected OR r.status NOT IN ('requested','quoted') THEN
  RAISE EXCEPTION 'service request changed' USING ERRCODE='40001';
 END IF;
 UPDATE logistics.service_requests SET status='cancelled',cancelled_from_revision=expected,quote_revision=NULL,
 revision=revision+1,updated_at=clock_timestamp() WHERE id=target RETURNING * INTO r;
 RETURN logistics.service_request_json(r);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.read_service_document(subject uuid,target bigint,document_id bigint,operator_view boolean) RETURNS bytea
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; result bytea;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL OR operator_view IS NULL THEN RETURN NULL; END IF;
 IF operator_view AND logistics.service_operator(subject) IS NULL THEN RETURN NULL; END IF;
 SELECT d.content INTO result FROM logistics.service_documents d JOIN logistics.service_requests r ON r.id=d.request_id
 WHERE r.id=target AND d.id=document_id AND (operator_view OR r.customer_person_id=actor);
 RETURN result;
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION logistics.service_operator(uuid),
 logistics.service_policy_json(logistics.service_policy_versions),
 logistics.service_request_json(logistics.service_requests),
 logistics.save_service_policy(uuid,text,bigint,text,boolean,boolean,text[],text,text),
 logistics.list_service_policies(uuid,boolean,text),
 logistics.create_service_request(uuid,uuid,text,bigint,text,text,double precision,double precision,text,double precision,double precision),
 logistics.service_request_for_actor(uuid,bigint,boolean),logistics.service_request_for_customer_key(uuid,uuid),
 logistics.list_service_requests(uuid,boolean,bigint),
 logistics.upload_service_document(uuid,bigint,bigint,uuid,text,bytea),
 logistics.quote_service_request(uuid,bigint,bigint,uuid,bigint,text,text,timestamptz),
 logistics.accept_service_quote(uuid,bigint,bigint),logistics.cancel_service_request(uuid,bigint,bigint),
 logistics.read_service_document(uuid,bigint,bigint,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION
 logistics.save_service_policy(uuid,text,bigint,text,boolean,boolean,text[],text,text),
 logistics.list_service_policies(uuid,boolean,text),
 logistics.create_service_request(uuid,uuid,text,bigint,text,text,double precision,double precision,text,double precision,double precision),
 logistics.service_request_for_actor(uuid,bigint,boolean),logistics.service_request_for_customer_key(uuid,uuid),
 logistics.list_service_requests(uuid,boolean,bigint),
 logistics.upload_service_document(uuid,bigint,bigint,uuid,text,bytea),
 logistics.quote_service_request(uuid,bigint,bigint,uuid,bigint,text,text,timestamptz),
 logistics.accept_service_quote(uuid,bigint,bigint),logistics.cancel_service_request(uuid,bigint,bigint),
 logistics.read_service_document(uuid,bigint,bigint,boolean) TO scope_runtime;
-- +goose Down
-- Forward recovery preserves immutable policy versions, requests, quotes and private documents.
