-- +goose Up
CREATE TABLE discovery.store_reviews (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 order_id bigint NOT NULL UNIQUE REFERENCES discovery.store_ratings(order_id),
 body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 500 AND body=btrim(body) AND body !~ '[[:cntrl:]]'),
 state text NOT NULL DEFAULT 'pending' CHECK (state IN ('pending','published','rejected')),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 decided_at timestamptz,
 decided_by bigint REFERENCES identity.people(id),
 decision_note text,
 CHECK ((state='pending' AND decided_at IS NULL AND decided_by IS NULL AND decision_note IS NULL) OR
        (state<>'pending' AND decided_at IS NOT NULL AND decided_by IS NOT NULL AND decision_note IS NOT NULL))
);
CREATE INDEX store_reviews_pending_idx ON discovery.store_reviews(id DESC) WHERE state='pending';
CREATE INDEX store_reviews_published_idx ON discovery.store_reviews(id DESC) WHERE state='published';
REVOKE ALL ON discovery.store_reviews FROM PUBLIC,scope_runtime;
REVOKE ALL ON SEQUENCE discovery.store_reviews_id_seq FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION discovery.review_json(v discovery.store_reviews, audience text) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT CASE audience
 WHEN 'customer' THEN jsonb_build_object('orderId',v.order_id,'state',v.state,'body',v.body)
 WHEN 'operator' THEN jsonb_build_object('id',v.id,'orderId',v.order_id,'storeId',r.store_id,'score',r.score,
  'body',v.body,'state',v.state,'createdAt',v.created_at)
 ELSE jsonb_build_object('id',v.id,'score',r.score,'body',v.body,'publishedAt',v.decided_at) END
 FROM discovery.store_ratings r WHERE r.order_id=v.order_id;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION discovery.customer_review(subject uuid,target bigint,submitted text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; v discovery.store_reviews%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL OR NOT EXISTS(SELECT 1 FROM discovery.store_ratings WHERE order_id=target AND customer_id=actor)
 THEN RETURN '404'::jsonb; END IF;
 IF submitted IS NOT NULL THEN
  IF char_length(submitted) NOT BETWEEN 1 AND 500 OR submitted<>btrim(submitted) OR submitted ~ '[[:cntrl:]]'
  THEN RETURN '400'::jsonb; END IF;
  INSERT INTO discovery.store_reviews(order_id,body) VALUES(target,submitted) ON CONFLICT(order_id) DO NOTHING;
 END IF;
 SELECT * INTO v FROM discovery.store_reviews WHERE order_id=target;
 IF NOT FOUND THEN RETURN jsonb_build_object('orderId',target,'state','none','body',NULL); END IF;
 IF submitted IS NOT NULL AND v.body<>submitted THEN RETURN '409'::jsonb; END IF;
 RETURN discovery.review_json(v,'customer');
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION discovery.review_operator(subject uuid) RETURNS bigint
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT l.person_id FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active';
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION discovery.review_queue(subject uuid,before_id bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF discovery.review_operator(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT * FROM discovery.store_reviews WHERE state='pending'
 AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(discovery.review_json(p,'operator') ORDER BY p.id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION discovery.decide_review(subject uuid,target bigint,decision text,note text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; v discovery.store_reviews%ROWTYPE;
BEGIN
 SELECT l.person_id INTO actor FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF l,o;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF decision NOT IN ('published','rejected') OR note IS NULL OR char_length(note) NOT BETWEEN 1 AND 500
 OR note<>btrim(note) OR note ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO v FROM discovery.store_reviews WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF v.state='pending' THEN
  UPDATE discovery.store_reviews SET state=decision,decided_at=clock_timestamp(),decided_by=actor,decision_note=note
   WHERE id=target RETURNING * INTO v;
 ELSIF v.state<>decision OR v.decided_by<>actor OR v.decision_note<>note THEN RETURN '409'::jsonb;
 END IF;
 RETURN discovery.review_json(v,'operator');
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION discovery.public_reviews(target bigint,before_id bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM merchants.direct_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT v.* FROM discovery.store_reviews v JOIN discovery.store_ratings r ON r.order_id=v.order_id
 WHERE r.store_id=target AND v.state='published' AND (before_id IS NULL OR v.id<before_id) ORDER BY v.id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(discovery.review_json(p,'public') ORDER BY p.id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_json(discovery.store_reviews,text),discovery.customer_review(uuid,bigint,text),
 discovery.review_operator(uuid),discovery.review_queue(uuid,bigint),discovery.decide_review(uuid,bigint,text,text),
 discovery.public_reviews(bigint,bigint) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION discovery.customer_review(uuid,bigint,text),discovery.review_queue(uuid,bigint),
 discovery.decide_review(uuid,bigint,text,text),discovery.public_reviews(bigint,bigint) TO scope_runtime;
