-- +goose Up
CREATE TABLE catalog.product_report_reviews (
 case_id bigint PRIMARY KEY REFERENCES support.cases(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 request_id uuid NOT NULL CHECK(request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 version text NOT NULL CHECK(version ~ '^[a-f0-9]{64}$'),
 decision text NOT NULL CHECK(decision IN ('confirmed','no_change')),
 reason text NOT NULL CHECK(char_length(reason) BETWEEN 1 AND 1000 AND reason=btrim(reason) AND reason !~ '[[:cntrl:]]'),
 current_snapshot jsonb,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(actor_id,request_id)
);

-- +goose StatementBegin
CREATE FUNCTION catalog.product_report_version(reported jsonb,current_value jsonb) RETURNS text
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT encode(sha256(convert_to(jsonb_build_object('reported',reported,'current',current_value)::text,'UTF8')),'hex');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.product_report_version(reported jsonb,current_value jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.product_report_review_json(r catalog.product_report_reviews) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
 SELECT jsonb_build_object('caseId',r.case_id,'actorId',r.actor_id,'version',r.version,
  'decision',r.decision,'reason',r.reason,'current',r.current_snapshot,'createdAt',r.created_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.product_report_review_json(r catalog.product_report_reviews) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.product_report_entry(target bigint,reported jsonb,body text,created_at timestamptz) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
 SELECT jsonb_build_object('caseId',target,'report',reported,'body',body,'createdAt',created_at,
  'current',cur.value,'version',catalog.product_report_version(reported,cur.value),
  'review',(SELECT catalog.product_report_review_json(r) FROM catalog.product_report_reviews r WHERE r.case_id=target))
 FROM (SELECT catalog.offer_report_snapshot((reported->>'offerId')::bigint,false) AS value) cur;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.product_report_entry(target bigint,reported jsonb,body text,created_at timestamptz) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.product_report_queue(subject uuid,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN '403'::jsonb; END IF;
 IF before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT * FROM support.catalogue_reports(before_id,NULL))
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(catalog.product_report_entry(
  p.case_id,p.snapshot,p.body,p.created_at) ORDER BY p.case_id DESC)
  FROM (SELECT * FROM page ORDER BY case_id DESC LIMIT 50) p),'[]'::jsonb),
  'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.product_report_queue(subject uuid,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.product_report_queue(subject uuid,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.review_product_report(subject uuid,target bigint,key uuid,version text,decision text,reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE actor bigint; r catalog.product_report_reviews%ROWTYPE; report record; current_value jsonb;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN '403'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 OR key IS NULL
  OR key='00000000-0000-0000-0000-000000000000'::uuid OR version IS NULL OR version !~ '^[a-f0-9]{64}$'
  OR decision IS NULL OR decision NOT IN ('confirmed','no_change') OR reason IS NULL
  OR char_length(reason) NOT BETWEEN 1 AND 1000 OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.catalog-report-actor:'||actor::text||':'||key::text,0));
 SELECT * INTO r FROM catalog.product_report_reviews WHERE actor_id=actor AND request_id=key;
 IF FOUND THEN
  IF r.case_id<>target OR r.version<>version OR r.decision<>decision OR r.reason<>reason THEN RETURN '409'::jsonb; END IF;
  RETURN catalog.product_report_review_json(r);
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.catalog-report-case:'||target::text,0));
 SELECT * INTO report FROM support.catalogue_reports(NULL,target);
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF EXISTS(SELECT FROM catalog.product_report_reviews WHERE case_id=target) THEN RETURN '409'::jsonb; END IF;
 IF NOT catalog.lock_report_identity((report.snapshot->>'offerId')::bigint) THEN RETURN '409'::jsonb; END IF;
 current_value:=catalog.offer_report_snapshot((report.snapshot->>'offerId')::bigint,false);
 IF catalog.product_report_version(report.snapshot,current_value)<>version THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.product_report_reviews(case_id,actor_id,request_id,version,decision,reason,current_snapshot)
 VALUES(target,actor,key,version,decision,reason,current_value) RETURNING * INTO r;
 RETURN catalog.product_report_review_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.review_product_report(subject uuid,target bigint,key uuid,version text,decision text,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.review_product_report(subject uuid,target bigint,key uuid,version text,decision text,reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.preserve_product_report_review() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'product report reviews are immutable' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.preserve_product_report_review() FROM PUBLIC;
