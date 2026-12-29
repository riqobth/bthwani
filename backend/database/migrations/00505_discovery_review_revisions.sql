-- +goose Up
ALTER TABLE discovery.store_reviews
 ADD COLUMN revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
 ADD COLUMN published_body text,
 ADD COLUMN published_at timestamptz,
 ADD CONSTRAINT store_review_public_snapshot CHECK ((published_body IS NULL)=(published_at IS NULL));
UPDATE discovery.store_reviews SET published_body=body,published_at=decided_at WHERE state='published';

CREATE TABLE discovery.store_review_history (
 review_id bigint NOT NULL REFERENCES discovery.store_reviews(id),
 revision bigint NOT NULL CHECK (revision>0),
 body text NOT NULL,
 state text NOT NULL CHECK (state IN ('pending','published','rejected')),
 decided_at timestamptz, decided_by bigint REFERENCES identity.people(id), decision_note text,
 PRIMARY KEY(review_id,revision)
);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.review_json(v discovery.store_reviews, audience text) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT CASE audience
 WHEN 'customer' THEN jsonb_build_object('orderId',v.order_id,'state',v.state,'body',v.body,'revision',v.revision::text)
 WHEN 'operator' THEN jsonb_build_object('id',v.id,'orderId',v.order_id,'storeId',r.store_id,'score',r.score,
  'body',v.body,'state',v.state,'createdAt',v.created_at,'revision',v.revision::text)
 ELSE jsonb_build_object('id',v.id,'score',r.score,'body',v.published_body,'publishedAt',v.published_at) END
 FROM discovery.store_ratings r WHERE r.order_id=v.order_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_json(v discovery.store_reviews, audience text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION discovery.edit_customer_review(subject uuid,target bigint,expected bigint,submitted text) RETURNS jsonb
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

DROP FUNCTION discovery.decide_review(uuid,bigint,text,text);
-- +goose StatementBegin
CREATE FUNCTION discovery.decide_review(subject uuid,target bigint,expected bigint,decision text,note text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v discovery.store_reviews%ROWTYPE;
BEGIN
 SELECT l.person_id INTO actor FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF l,o;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected<1 OR decision IS NULL OR decision NOT IN ('published','rejected') OR note IS NULL
 OR char_length(note) NOT BETWEEN 1 AND 500 OR note<>btrim(note) OR note ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO v FROM discovery.store_reviews WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF v.revision<>expected THEN RETURN '409'::jsonb; END IF;
 IF v.state='pending' THEN
  UPDATE discovery.store_reviews SET state=decision,decided_at=clock_timestamp(),decided_by=actor,decision_note=note,
   published_body=CASE WHEN decision='published' THEN body ELSE published_body END,
   published_at=CASE WHEN decision='published' THEN clock_timestamp() ELSE published_at END
   WHERE id=target RETURNING * INTO v;
 ELSIF v.state<>decision OR v.decided_by<>actor OR v.decision_note<>note THEN RETURN '409'::jsonb;
 END IF;
 RETURN discovery.review_json(v,'operator');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.decide_review(subject uuid,target bigint,expected bigint,decision text,note text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.decide_review(subject uuid,target bigint,expected bigint,decision text,note text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.public_reviews(target bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM merchants.published_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT v.* FROM discovery.store_reviews v JOIN discovery.store_ratings r ON r.order_id=v.order_id
 WHERE r.store_id=target AND v.published_body IS NOT NULL AND (before_id IS NULL OR v.id<before_id) ORDER BY v.id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(discovery.review_json(p,'public') ORDER BY p.id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.public_reviews(target bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.public_reviews(target bigint,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.customer_review(subject uuid,target bigint,submitted text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v discovery.store_reviews%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM discovery.store_ratings WHERE order_id=target AND customer_id=actor FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF submitted IS NOT NULL THEN
  IF char_length(submitted) NOT BETWEEN 1 AND 500 OR submitted<>btrim(submitted) OR submitted ~ '[[:cntrl:]]'
  THEN RETURN '400'::jsonb; END IF;
  INSERT INTO discovery.store_reviews(order_id,body) VALUES(target,submitted) ON CONFLICT(order_id) DO NOTHING;
 END IF;
 SELECT * INTO v FROM discovery.store_reviews WHERE order_id=target;
 IF NOT FOUND THEN RETURN jsonb_build_object('orderId',target,'state','none','body',NULL,'revision',NULL); END IF;
 IF submitted IS NOT NULL AND v.body<>submitted THEN RETURN '409'::jsonb; END IF;
 RETURN discovery.review_json(v,'customer');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.customer_review(subject uuid,target bigint,submitted text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.customer_review(subject uuid,target bigint,submitted text) TO scope_runtime;
