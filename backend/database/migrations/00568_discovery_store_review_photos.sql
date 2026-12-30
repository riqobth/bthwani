-- +goose Up
ALTER TABLE discovery.store_reviews ADD COLUMN published_revision bigint CHECK(published_revision>0);
UPDATE discovery.store_reviews SET published_revision=revision WHERE published_body IS NOT NULL;

CREATE TABLE discovery.store_review_photos (
 review_id bigint PRIMARY KEY REFERENCES discovery.store_reviews(id),
 revision bigint NOT NULL DEFAULT 0 CHECK(revision>=0),
 candidate bytea, candidate_text_revision bigint, published bytea, published_text_revision bigint,
 CHECK((candidate IS NULL)=(candidate_text_revision IS NULL)),
 CHECK((published IS NULL)=(published_text_revision IS NULL)),
 CHECK(candidate IS NULL OR octet_length(candidate) BETWEEN 16 AND 2097152),
 CHECK(published IS NULL OR octet_length(published) BETWEEN 16 AND 2097152)
);
CREATE TABLE discovery.store_review_photo_receipts (
 review_id bigint NOT NULL REFERENCES discovery.store_reviews(id),
 request_id uuid NOT NULL, actor_id bigint NOT NULL REFERENCES identity.people(id),
 command jsonb NOT NULL, resulting_revision bigint NOT NULL CHECK(resulting_revision>0),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(review_id,request_id)
);

-- +goose StatementBegin
CREATE FUNCTION discovery.review_photo(subject uuid,target bigint,mode text,action text,request uuid,expected bigint,text_revision bigint,content bytea,note text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v discovery.store_reviews%ROWTYPE; p discovery.store_review_photos%ROWTYPE;
 receipt discovery.store_review_photo_receipts%ROWTYPE; cmd jsonb; wanted bigint;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF mode='customer' THEN
  SELECT s.* INTO v FROM discovery.store_reviews s JOIN discovery.store_ratings r ON r.order_id=s.order_id
   JOIN commerce.orders o ON o.id=r.order_id AND o.customer_person_id=actor AND o.status='completed'
   WHERE s.order_id=target AND r.customer_id=actor FOR UPDATE OF s;
 ELSIF mode='operator' THEN
  PERFORM 1 FROM operators.operators WHERE person_id=actor FOR SHARE;
  IF discovery.review_operator(subject) IS DISTINCT FROM actor THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO v FROM discovery.store_reviews WHERE id=target FOR UPDATE;
 ELSE RETURN '400'::jsonb;
 END IF;
 IF v.id IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO p FROM discovery.store_review_photos WHERE review_id=v.id FOR UPDATE;
 IF NOT FOUND THEN p.revision:=0; END IF;
 IF action<>'read' THEN
  IF request IS NULL OR expected IS NULL OR expected<0 OR expected>=9223372036854775807
   OR text_revision IS NULL OR text_revision<1 OR action NOT IN ('upload','discard','remove','approve','reject')
   OR (mode='customer' AND action NOT IN ('upload','discard','remove'))
   OR (mode='operator' AND action NOT IN ('approve','reject'))
   OR (action='upload' AND (content IS NULL OR octet_length(content) NOT BETWEEN 16 AND 2097152))
   OR (action<>'upload' AND content IS NOT NULL)
   OR (mode='operator' AND (note IS NULL OR char_length(note) NOT BETWEEN 1 AND 500 OR note<>btrim(note) OR note ~ '[[:cntrl:]]'))
   OR (mode='customer' AND note IS NOT NULL) THEN RETURN '400'::jsonb; END IF;
  cmd:=jsonb_build_object('action',action,'expected',expected,'textRevision',text_revision,
   'digest',CASE WHEN content IS NOT NULL THEN encode(sha256(content),'hex') END,'note',note);
  SELECT * INTO receipt FROM discovery.store_review_photo_receipts WHERE review_id=v.id AND request_id=request;
  IF FOUND THEN
   IF receipt.actor_id<>actor OR receipt.command<>cmd OR receipt.resulting_revision<>p.revision THEN RETURN '409'::jsonb; END IF;
  ELSE
   IF expected<>p.revision OR text_revision<>v.revision OR v.state IN ('withdrawn','removed') THEN RETURN '409'::jsonb; END IF;
   wanted:=CASE WHEN v.state='pending' THEN v.revision+1 WHEN v.state='published' THEN v.published_revision END;
   IF action='upload' AND wanted IS NULL THEN RETURN '409'::jsonb; END IF;
   IF action IN ('approve','reject') AND (p.candidate IS NULL OR v.state<>'published'
     OR p.candidate_text_revision IS DISTINCT FROM v.published_revision) THEN RETURN '409'::jsonb; END IF;
   IF action='discard' AND p.candidate IS NULL OR action='remove' AND p.published IS NULL THEN RETURN '409'::jsonb; END IF;
   INSERT INTO discovery.store_review_photos(review_id) VALUES(v.id) ON CONFLICT DO NOTHING;
   UPDATE discovery.store_review_photos SET revision=revision+1,
    candidate=CASE WHEN action='upload' THEN content WHEN action IN ('discard','approve','reject') THEN NULL ELSE candidate END,
    candidate_text_revision=CASE WHEN action='upload' THEN wanted WHEN action IN ('discard','approve','reject') THEN NULL ELSE candidate_text_revision END,
    published=CASE WHEN action='approve' THEN p.candidate WHEN action='remove' THEN NULL ELSE published END,
    published_text_revision=CASE WHEN action='approve' THEN v.published_revision WHEN action='remove' THEN NULL ELSE published_text_revision END
    WHERE review_id=v.id RETURNING * INTO p;
   INSERT INTO discovery.store_review_photo_receipts(review_id,request_id,actor_id,command,resulting_revision)
    VALUES(v.id,request,actor,cmd,p.revision);
  END IF;
 END IF;
 RETURN jsonb_build_object('reviewId',v.id,'revision',p.revision::text,'textRevision',v.revision::text,
  'candidate',p.candidate IS NOT NULL,'published',p.published IS NOT NULL AND p.published_text_revision IS NOT DISTINCT FROM v.published_revision,
  'canApprove',p.candidate IS NOT NULL AND v.state='published' AND p.candidate_text_revision IS NOT DISTINCT FROM v.published_revision);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_photo(subject uuid,target bigint,mode text,action text,request uuid,expected bigint,text_revision bigint,content bytea,note text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.review_photo(subject uuid,target bigint,mode text,action text,request uuid,expected bigint,text_revision bigint,content bytea,note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.review_photo_image(subject uuid,target bigint,mode text,kind text) RETURNS bytea
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result bytea;
BEGIN
 IF mode='public' AND kind='published' THEN
  SELECT p.published INTO result FROM discovery.store_review_photos p JOIN discovery.store_reviews v ON v.id=p.review_id
   JOIN discovery.store_ratings r ON r.order_id=v.order_id JOIN merchants.published_stores s ON s.id=r.store_id
   WHERE v.id=target AND v.published_body IS NOT NULL AND p.published_text_revision=v.published_revision;
  RETURN result;
 END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF mode='customer' THEN
  SELECT CASE WHEN kind='candidate' THEN p.candidate WHEN kind='published' AND p.published_text_revision=v.published_revision THEN p.published END
   INTO result FROM discovery.store_review_photos p JOIN discovery.store_reviews v ON v.id=p.review_id
   JOIN discovery.store_ratings r ON r.order_id=v.order_id AND r.customer_id=actor
   WHERE v.order_id=target AND v.state NOT IN ('withdrawn','removed');
 ELSIF mode='operator' AND discovery.review_operator(subject)=actor THEN
  SELECT CASE WHEN kind='candidate' THEN p.candidate WHEN kind='published' AND p.published_text_revision=v.published_revision THEN p.published END
   INTO result FROM discovery.store_review_photos p JOIN discovery.store_reviews v ON v.id=p.review_id
   WHERE v.id=target AND v.state NOT IN ('withdrawn','removed');
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_photo_image(subject uuid,target bigint,mode text,kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.review_photo_image(subject uuid,target bigint,mode text,kind text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.review_photo_queue(subject uuid,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF discovery.review_operator(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT v.id,r.store_id,v.published_body,v.revision,p.revision AS photo_revision
  FROM discovery.store_review_photos p JOIN discovery.store_reviews v ON v.id=p.review_id
  JOIN discovery.store_ratings r ON r.order_id=v.order_id
  WHERE p.candidate IS NOT NULL AND v.state='published' AND p.candidate_text_revision=v.published_revision
   AND (before_id IS NULL OR v.id<before_id) ORDER BY v.id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
  'reviewId',q.id,'storeId',q.store_id,'body',q.published_body,'textRevision',q.revision::text,
  'revision',q.photo_revision::text) ORDER BY q.id DESC) FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) q),'[]'::jsonb),
  'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_photo_queue(subject uuid,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.review_photo_queue(subject uuid,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.public_reviews(target bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT v.* FROM discovery.store_reviews v JOIN discovery.store_ratings r ON r.order_id=v.order_id
 WHERE r.store_id=target AND v.published_body IS NOT NULL AND (before_id IS NULL OR v.id<before_id) ORDER BY v.id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(discovery.review_json(v,'public') ||
  jsonb_build_object('hasPhoto',EXISTS(SELECT FROM discovery.store_review_photos p WHERE p.review_id=v.id
    AND p.published IS NOT NULL AND p.published_text_revision=v.published_revision)) ORDER BY v.id DESC)
  FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) v),'[]'::jsonb),'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.public_reviews(target bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.public_reviews(target bigint,before_id bigint) TO scope_runtime;
