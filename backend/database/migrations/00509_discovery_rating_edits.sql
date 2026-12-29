-- +goose Up
ALTER TABLE discovery.store_ratings ADD COLUMN revision bigint NOT NULL DEFAULT 1 CHECK(revision>0);
ALTER TABLE discovery.store_reviews ADD COLUMN published_score integer CHECK(published_score BETWEEN 1 AND 5);
UPDATE discovery.store_reviews v SET published_score=r.score FROM discovery.store_ratings r
 WHERE r.order_id=v.order_id AND v.published_body IS NOT NULL;
CREATE TABLE discovery.store_rating_history (
 order_id bigint NOT NULL REFERENCES discovery.store_ratings(order_id),
 revision bigint NOT NULL CHECK(revision>0), score integer NOT NULL CHECK(score BETWEEN 1 AND 5),
 PRIMARY KEY(order_id,revision)
);
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.review_json(v discovery.store_reviews, audience text) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT CASE audience
 WHEN 'customer' THEN jsonb_build_object('orderId',v.order_id,'state',v.state,'body',v.body,'revision',v.revision::text)
 WHEN 'operator' THEN jsonb_build_object('id',v.id,'orderId',v.order_id,'storeId',r.store_id,'score',r.score,
  'body',v.body,'state',v.state,'createdAt',v.created_at,'revision',v.revision::text)
 ELSE jsonb_build_object('id',v.id,'score',coalesce(v.published_score,r.score),'body',v.published_body,'publishedAt',v.published_at) END
 FROM discovery.store_ratings r WHERE r.order_id=v.order_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_json(v discovery.store_reviews, audience text) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.decide_review(subject uuid,target bigint,expected bigint,decision text,note text) RETURNS jsonb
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
   published_score=CASE WHEN decision='published' THEN (SELECT score FROM discovery.store_ratings WHERE order_id=v.order_id) ELSE published_score END,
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
DROP FUNCTION discovery.order_store_rating(uuid,bigint,integer);
-- +goose StatementBegin
CREATE FUNCTION discovery.order_store_rating(subject uuid,target bigint,desired integer,expected bigint) RETURNS jsonb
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
   IF FOUND THEN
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
CREATE OR REPLACE FUNCTION discovery.store_rating(target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM merchants.published_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('storeId',target,'count',count(*),'total',coalesce(sum(score),0),
  'counts',jsonb_build_array(count(*) FILTER (WHERE score=1),count(*) FILTER (WHERE score=2),
   count(*) FILTER (WHERE score=3),count(*) FILTER (WHERE score=4),count(*) FILTER (WHERE score=5)))
 INTO result FROM (SELECT coalesce(v.published_score,r.score) AS score FROM discovery.store_ratings r
 LEFT JOIN discovery.store_reviews v ON v.order_id=r.order_id WHERE r.store_id=target) scores;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.store_rating(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.store_rating(target bigint) TO scope_runtime;
