-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION discovery.customer_review(subject uuid, target bigint, submitted text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION discovery.customer_review(subject uuid, target bigint, submitted text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.customer_review(subject uuid, target bigint, submitted text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.decide_review(subject uuid, target bigint, decision text, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION discovery.decide_review(subject uuid, target bigint, decision text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.decide_review(subject uuid, target bigint, decision text, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.order_store_rating(subject uuid, target bigint, desired integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; o commerce.orders%ROWTYPE; rating discovery.store_ratings%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target AND customer_person_id=actor FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF o.status<>'completed' THEN RETURN '409'::jsonb; END IF;
 IF desired IS NOT NULL THEN
  IF desired NOT BETWEEN 1 AND 5 THEN RETURN '400'::jsonb; END IF;
  INSERT INTO discovery.store_ratings(order_id,store_id,customer_id,score) VALUES(o.id,o.store_id,actor,desired)
   ON CONFLICT(order_id) DO NOTHING;
 END IF;
 SELECT * INTO rating FROM discovery.store_ratings WHERE order_id=o.id;
 IF desired IS NOT NULL AND rating.score IS DISTINCT FROM desired THEN RETURN '409'::jsonb; END IF;
 RETURN jsonb_build_object('orderId',o.id,'storeId',o.store_id,'score',rating.score);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.order_store_rating(subject uuid, target bigint, desired integer) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.order_store_rating(subject uuid, target bigint, desired integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.public_reviews(target bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM merchants.published_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT v.* FROM discovery.store_reviews v JOIN discovery.store_ratings r ON r.order_id=v.order_id
 WHERE r.store_id=target AND v.state='published' AND (before_id IS NULL OR v.id<before_id) ORDER BY v.id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(discovery.review_json(p,'public') ORDER BY p.id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.public_reviews(target bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.public_reviews(target bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.review_json(v discovery.store_reviews, audience text) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE audience
 WHEN 'customer' THEN jsonb_build_object('orderId',v.order_id,'state',v.state,'body',v.body)
 WHEN 'operator' THEN jsonb_build_object('id',v.id,'orderId',v.order_id,'storeId',r.store_id,'score',r.score,
  'body',v.body,'state',v.state,'createdAt',v.created_at)
 ELSE jsonb_build_object('id',v.id,'score',r.score,'body',v.body,'publishedAt',v.decided_at) END
 FROM discovery.store_ratings r WHERE r.order_id=v.order_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_json(v discovery.store_reviews, audience text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION discovery.review_operator(subject uuid) RETURNS bigint
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT l.person_id FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active';
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_operator(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION discovery.review_queue(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION discovery.review_queue(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.review_queue(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.store_rating(target bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM merchants.published_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('storeId',target,'count',count(*),'total',coalesce(sum(score),0),
  'counts',jsonb_build_array(count(*) FILTER (WHERE score=1),count(*) FILTER (WHERE score=2),
   count(*) FILTER (WHERE score=3),count(*) FILTER (WHERE score=4),count(*) FILTER (WHERE score=5)))
 INTO result FROM discovery.store_ratings WHERE store_id=target;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.store_rating(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.store_rating(target bigint) TO scope_runtime;
