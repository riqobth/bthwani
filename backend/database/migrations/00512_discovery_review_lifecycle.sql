-- +goose Up
ALTER TABLE discovery.store_reviews DROP CONSTRAINT store_reviews_state_check,
 ADD CONSTRAINT store_reviews_state_check CHECK(state IN ('pending','published','rejected','withdrawn','removed'));
ALTER TABLE discovery.store_review_history DROP CONSTRAINT store_review_history_state_check,
 ADD CONSTRAINT store_review_history_state_check CHECK(state IN ('pending','published','rejected','withdrawn','removed'));
CREATE TABLE discovery.store_review_responses (
 id bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
 review_id bigint NOT NULL REFERENCES discovery.store_reviews(id),
 publication_at timestamptz NOT NULL,
 merchant_id bigint NOT NULL REFERENCES merchants.merchants(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 kind text NOT NULL CHECK(kind IN ('reply','report')),
 body text NOT NULL CHECK(char_length(body) BETWEEN 1 AND 500 AND body=btrim(body) AND body !~ '[[:cntrl:]]'),
 snapshot_body text NOT NULL,
 snapshot_score integer NOT NULL CHECK(snapshot_score BETWEEN 1 AND 5),
 resolution text, resolved_at timestamptz, resolved_by bigint REFERENCES identity.people(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK ((resolution IS NULL)=(resolved_at IS NULL) AND (resolved_at IS NULL)=(resolved_by IS NULL)),
 PRIMARY KEY(review_id,publication_at,merchant_id,kind)
);
CREATE TABLE discovery.store_review_removals (
 review_id bigint NOT NULL REFERENCES discovery.store_reviews(id),
 expected_revision bigint NOT NULL CHECK(expected_revision>0),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 note text NOT NULL CHECK(char_length(note) BETWEEN 1 AND 500 AND note=btrim(note) AND note !~ '[[:cntrl:]]'),
 PRIMARY KEY(review_id,expected_revision)
);
-- +goose StatementBegin
CREATE FUNCTION discovery.review_lifecycle(subject uuid,target bigint,store bigint,expected bigint,action text,body_input text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; merchant bigint; v discovery.store_reviews%ROWTYPE; saved text;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected<1 OR expected>=9223372036854775807 THEN RETURN '400'::jsonb; END IF;
 IF action='withdraw' THEN
  SELECT s.* INTO v FROM discovery.store_reviews s JOIN discovery.store_ratings r ON r.order_id=s.order_id
   WHERE s.order_id=target AND r.customer_id=actor FOR UPDATE OF s;
 ELSIF action='remove' THEN
  PERFORM 1 FROM operators.operators WHERE person_id=actor AND state='active' FOR SHARE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO v FROM discovery.store_reviews WHERE id=target FOR UPDATE;
 ELSIF action IN ('reply','report') THEN
  SELECT m.id INTO merchant FROM merchants.merchants m JOIN merchants.store_owners o ON o.merchant_id=m.id
   JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
   WHERE m.person_id=actor AND o.store_id=store FOR SHARE OF m,o,g;
  IF merchant IS NULL THEN RETURN '404'::jsonb; END IF;
  SELECT s.* INTO v FROM discovery.store_reviews s JOIN discovery.store_ratings r ON r.order_id=s.order_id
   WHERE s.id=target AND r.store_id=store AND s.published_body IS NOT NULL FOR UPDATE OF s;
 ELSE RETURN '400'::jsonb;
 END IF;
 IF v.id IS NULL THEN RETURN '404'::jsonb; END IF;
 IF action IN ('remove','reply','report') AND (body_input IS NULL OR char_length(body_input) NOT BETWEEN 1 AND 500
  OR body_input<>btrim(body_input) OR body_input ~ '[[:cntrl:]]') THEN RETURN '400'::jsonb; END IF;
 IF action='remove' THEN
  IF v.revision=expected+1 AND EXISTS(SELECT 1 FROM discovery.store_review_removals r
   WHERE r.review_id=v.id AND r.expected_revision=expected AND r.actor_id=actor AND r.note=body_input)
  THEN RETURN discovery.review_json(v,'operator'); END IF;
  IF v.revision<>expected OR v.published_body IS NULL THEN RETURN '409'::jsonb; END IF;
  INSERT INTO discovery.store_review_removals VALUES(v.id,expected,actor,body_input);
  INSERT INTO discovery.store_review_history VALUES(v.id,v.revision,v.body,v.state,v.decided_at,v.decided_by,v.decision_note);
  UPDATE discovery.store_reviews SET state=CASE WHEN state='published' THEN 'removed' ELSE state END,
   revision=revision+1,published_body=NULL,published_at=NULL,published_score=NULL,
   decided_at=CASE WHEN state='published' THEN clock_timestamp() ELSE decided_at END,
   decided_by=CASE WHEN state='published' THEN actor ELSE decided_by END,
   decision_note=CASE WHEN state='published' THEN body_input ELSE decision_note END
   WHERE id=v.id RETURNING * INTO v;
  RETURN discovery.review_json(v,'operator');
 END IF;
 IF action='withdraw' THEN
  IF v.state='withdrawn' AND v.revision=expected+1 AND v.decided_by=actor AND v.decision_note='Customer withdrew review' THEN
   RETURN discovery.review_json(v,'customer');
  END IF;
  IF v.revision<>expected OR v.state IN ('withdrawn','removed') THEN RETURN '409'::jsonb; END IF;
  INSERT INTO discovery.store_review_history VALUES(v.id,v.revision,v.body,v.state,v.decided_at,v.decided_by,v.decision_note);
  UPDATE discovery.store_reviews SET state='withdrawn',revision=revision+1,published_body=NULL,published_at=NULL,published_score=NULL,
   decided_at=clock_timestamp(),decided_by=actor,decision_note='Customer withdrew review'
   WHERE id=v.id RETURNING * INTO v;
  RETURN discovery.review_json(v,'customer');
 END IF;
 IF v.revision<>expected THEN RETURN '409'::jsonb; END IF;
 INSERT INTO discovery.store_review_responses(review_id,publication_at,merchant_id,actor_id,kind,body,snapshot_body,snapshot_score)
  VALUES(v.id,v.published_at,merchant,actor,action,body_input,v.published_body,v.published_score) ON CONFLICT DO NOTHING;
 SELECT body INTO saved FROM discovery.store_review_responses WHERE review_id=v.id AND publication_at=v.published_at
  AND merchant_id=merchant AND kind=action;
 IF saved<>body_input THEN RETURN '409'::jsonb; END IF;
 RETURN discovery.merchant_review_json(v,merchant);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_lifecycle(subject uuid,target bigint,store bigint,expected bigint,action text,body_input text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.review_lifecycle(subject uuid,target bigint,store bigint,expected bigint,action text,body_input text) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION discovery.merchant_review_json(v discovery.store_reviews, merchant bigint) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',v.id,'score',v.published_score,'body',v.published_body,
 'publishedAt',v.published_at,'revision',v.revision::text,
 'reply',(SELECT body FROM discovery.store_review_responses WHERE review_id=v.id AND publication_at=v.published_at AND merchant_id=merchant AND kind='reply'),
 'reported',EXISTS(SELECT FROM discovery.store_review_responses WHERE review_id=v.id AND publication_at=v.published_at AND merchant_id=merchant AND kind='report'));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.merchant_review_json(v discovery.store_reviews, merchant bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION discovery.merchant_reviews(subject uuid,store bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE merchant bigint; result jsonb;
BEGIN
 SELECT m.id INTO merchant FROM identity.identity_links l JOIN merchants.merchants m ON m.person_id=l.person_id
 JOIN merchants.store_owners o ON o.merchant_id=m.id JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=store FOR SHARE OF l,m,o,g;
 IF merchant IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT v.* FROM discovery.store_reviews v JOIN discovery.store_ratings r ON r.order_id=v.order_id
 WHERE r.store_id=store AND v.published_body IS NOT NULL AND (before_id IS NULL OR v.id<before_id) ORDER BY v.id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(discovery.merchant_review_json(p,merchant) ORDER BY p.id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.merchant_reviews(subject uuid,store bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.merchant_reviews(subject uuid,store bigint,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.edit_customer_review(subject uuid,target bigint,expected bigint,submitted text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v discovery.store_reviews%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 SELECT s.* INTO v FROM discovery.store_reviews s JOIN discovery.store_ratings r ON r.order_id=s.order_id
 JOIN commerce.orders o ON o.id=r.order_id
 WHERE s.order_id=target AND r.customer_id=actor AND o.customer_person_id=actor AND o.status='completed' FOR UPDATE OF s;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected<1 OR expected>=9223372036854775807 OR submitted IS NULL
 OR char_length(submitted) NOT BETWEEN 1 AND 500 OR submitted<>btrim(submitted) OR submitted ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 IF v.state IN ('withdrawn','removed') THEN RETURN '409'::jsonb; END IF;
 IF v.revision=expected+1 AND v.body=submitted THEN RETURN discovery.review_json(v,'customer'); END IF;
 IF v.revision<>expected THEN RETURN '409'::jsonb; END IF;
 IF v.body=submitted THEN RETURN discovery.review_json(v,'customer'); END IF;
 INSERT INTO discovery.store_review_history VALUES(v.id,v.revision,v.body,v.state,v.decided_at,v.decided_by,v.decision_note);
 UPDATE discovery.store_reviews SET body=submitted,state='pending',revision=revision+1,
  decided_at=NULL,decided_by=NULL,decision_note=NULL WHERE id=v.id RETURNING * INTO v;
 RETURN discovery.review_json(v,'customer');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.edit_customer_review(subject uuid,target bigint,expected bigint,submitted text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.edit_customer_review(subject uuid,target bigint,expected bigint,submitted text) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.order_store_rating(subject uuid,target bigint,desired integer,expected bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; o commerce.orders%ROWTYPE; rating discovery.store_ratings%ROWTYPE;
 v discovery.store_reviews%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target AND customer_person_id=actor FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF o.status<>'completed' THEN RETURN '409'::jsonb; END IF;
 IF desired IS NOT NULL AND desired NOT BETWEEN 1 AND 5 OR expected IS NOT NULL AND
  (desired IS NULL OR expected<1 OR expected>=9223372036854775807) THEN RETURN '400'::jsonb; END IF;
 IF desired IS NOT NULL AND expected IS NULL THEN
  INSERT INTO discovery.store_ratings(order_id,store_id,customer_id,score)
   VALUES(o.id,o.store_id,actor,desired) ON CONFLICT(order_id) DO NOTHING;
 END IF;
 IF desired IS NULL THEN
  SELECT * INTO rating FROM discovery.store_ratings WHERE order_id=o.id;
 ELSE
  SELECT * INTO rating FROM discovery.store_ratings WHERE order_id=o.id FOR UPDATE;
 END IF;
 IF desired IS NOT NULL THEN
  IF rating.order_id IS NULL THEN RETURN '409'::jsonb; END IF;
  IF expected IS NULL THEN
   IF rating.score<>desired THEN RETURN '409'::jsonb; END IF;
  ELSIF rating.revision=expected+1 AND rating.score=desired THEN
   NULL;
  ELSIF rating.revision<>expected THEN RETURN '409'::jsonb;
  ELSIF rating.score<>desired THEN
   SELECT * INTO v FROM discovery.store_reviews WHERE order_id=o.id FOR UPDATE;
   IF FOUND AND v.state NOT IN ('withdrawn','removed') THEN
    INSERT INTO discovery.store_review_history VALUES(v.id,v.revision,v.body,v.state,v.decided_at,v.decided_by,v.decision_note);
    UPDATE discovery.store_reviews SET revision=revision+1,state='pending',decided_at=NULL,
     decided_by=NULL,decision_note=NULL WHERE id=v.id;
   END IF;
   INSERT INTO discovery.store_rating_history VALUES(rating.order_id,rating.revision,rating.score);
   UPDATE discovery.store_ratings SET score=desired,revision=revision+1 WHERE order_id=o.id RETURNING * INTO rating;
  END IF;
 END IF;
 RETURN jsonb_build_object('orderId',o.id,'storeId',o.store_id,'score',rating.score,'revision',rating.revision::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.order_store_rating(subject uuid,target bigint,desired integer,expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.order_store_rating(subject uuid,target bigint,desired integer,expected bigint) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.review_json(v discovery.store_reviews, audience text) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT CASE audience
 WHEN 'customer' THEN jsonb_build_object('orderId',v.order_id,'state',v.state,'body',v.body,'revision',v.revision::text)
 WHEN 'operator' THEN jsonb_build_object('id',v.id,'orderId',v.order_id,'storeId',r.store_id,'score',r.score,
  'body',v.body,'state',v.state,'createdAt',v.created_at,'revision',v.revision::text)
 ELSE jsonb_build_object('id',v.id,'score',coalesce(v.published_score,r.score),'body',v.published_body,'publishedAt',v.published_at,'reply',(SELECT x.body FROM discovery.store_review_responses x JOIN merchants.store_owners o ON o.merchant_id=x.merchant_id AND o.store_id=r.store_id WHERE x.review_id=v.id AND x.publication_at=v.published_at AND x.kind='reply')) END
 FROM discovery.store_ratings r WHERE r.order_id=v.order_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_json(v discovery.store_reviews, audience text) FROM PUBLIC;

-- Published snapshots remain discoverable for authorized removal even when an edit is pending.
-- +goose StatementBegin
CREATE FUNCTION discovery.published_review_queue(subject uuid,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF discovery.review_operator(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT * FROM discovery.store_reviews WHERE published_body IS NOT NULL
  AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(
  discovery.review_json(p,'operator')||jsonb_build_object('body',p.published_body,'score',p.published_score,'state','published',
   'report',(SELECT x.body FROM discovery.store_review_responses x WHERE x.review_id=p.id
     AND x.publication_at=p.published_at AND x.kind='report' ORDER BY x.created_at DESC LIMIT 1))
  ORDER BY p.id DESC) FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),
  'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.published_review_queue(subject uuid,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.published_review_queue(subject uuid,before_id bigint) TO scope_runtime;

-- A decision changes the revision so actions prepared against the previous
-- published snapshot cannot affect a newly approved publication.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.decide_review(subject uuid,target bigint,expected bigint,decision text,note text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v discovery.store_reviews%ROWTYPE;
BEGIN
 SELECT l.person_id INTO actor FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF l,o;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected<1 OR expected>=9223372036854775807 OR decision IS NULL
 OR decision NOT IN ('published','rejected') OR note IS NULL OR char_length(note) NOT BETWEEN 1 AND 500
 OR note<>btrim(note) OR note ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO v FROM discovery.store_reviews WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF v.revision=expected+1 AND v.state=decision AND v.decided_by=actor AND v.decision_note=note
 THEN RETURN discovery.review_json(v,'operator'); END IF;
 IF v.revision<>expected OR v.state<>'pending' THEN RETURN '409'::jsonb; END IF;
 INSERT INTO discovery.store_review_history VALUES(v.id,v.revision,v.body,v.state,v.decided_at,v.decided_by,v.decision_note);
 UPDATE discovery.store_reviews SET state=decision,revision=revision+1,decided_at=clock_timestamp(),decided_by=actor,decision_note=note,
 published_body=CASE WHEN decision='published' THEN body ELSE published_body END,
 published_score=CASE WHEN decision='published' THEN (SELECT score FROM discovery.store_ratings WHERE order_id=v.order_id) ELSE published_score END,
 published_at=CASE WHEN decision='published' THEN clock_timestamp() ELSE published_at END
 WHERE id=target RETURNING * INTO v;
 RETURN discovery.review_json(v,'operator');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.decide_review(subject uuid,target bigint,expected bigint,decision text,note text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.decide_review(subject uuid,target bigint,expected bigint,decision text,note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.review_report_queue(subject uuid,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF discovery.review_operator(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
 SELECT x.*,r.store_id FROM discovery.store_review_responses x
 JOIN discovery.store_reviews v ON v.id=x.review_id JOIN discovery.store_ratings r ON r.order_id=v.order_id
 WHERE x.kind='report' AND (before_id IS NULL OR x.id<before_id) ORDER BY x.id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
 'id',p.id,'reviewId',p.review_id,'storeId',p.store_id,'score',p.snapshot_score,
 'body',p.snapshot_body,'report',p.body,'createdAt',p.created_at,'resolution',p.resolution,'resolvedAt',p.resolved_at)
 ORDER BY p.id DESC) FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),
 'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_report_queue(subject uuid,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.review_report_queue(subject uuid,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.resolve_review_report(subject uuid,target bigint,note text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; x discovery.store_review_responses%ROWTYPE;
BEGIN
 SELECT l.person_id INTO actor FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF l,o;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF note IS NULL OR char_length(note) NOT BETWEEN 1 AND 500 OR note<>btrim(note) OR note ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO x FROM discovery.store_review_responses WHERE id=target AND kind='report' FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF x.resolved_at IS NOT NULL THEN
  IF x.resolved_by<>actor OR x.resolution<>note THEN RETURN '409'::jsonb; END IF;
 ELSE
  UPDATE discovery.store_review_responses SET resolution=note,resolved_at=clock_timestamp(),resolved_by=actor
   WHERE id=target RETURNING * INTO x;
 END IF;
 RETURN jsonb_build_object('id',x.id,'resolvedAt',x.resolved_at,'resolution',x.resolution);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.resolve_review_report(subject uuid,target bigint,note text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.resolve_review_report(subject uuid,target bigint,note text) TO scope_runtime;
