-- +goose Up
CREATE TABLE discovery.review_photo_subjects (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 store_review_id bigint UNIQUE REFERENCES discovery.store_reviews(id),
 product_order_id bigint, product_id bigint,
 FOREIGN KEY(product_order_id,product_id) REFERENCES discovery.product_ratings(order_id,product_id),
 UNIQUE(product_order_id,product_id),
 CHECK((store_review_id IS NOT NULL AND product_order_id IS NULL AND product_id IS NULL)
    OR (store_review_id IS NULL AND product_order_id IS NOT NULL AND product_id IS NOT NULL))
);
CREATE TABLE discovery.review_photos (
 subject_id bigint PRIMARY KEY REFERENCES discovery.review_photo_subjects(id),
 revision bigint NOT NULL DEFAULT 0 CHECK(revision>=0),
 candidate bytea,candidate_text_revision bigint,published bytea,published_text_revision bigint,
 CHECK((candidate IS NULL)=(candidate_text_revision IS NULL)),
 CHECK((published IS NULL)=(published_text_revision IS NULL)),
 CHECK(candidate IS NULL OR octet_length(candidate) BETWEEN 16 AND 2097152),
 CHECK(published IS NULL OR octet_length(published) BETWEEN 16 AND 2097152)
);
CREATE TABLE discovery.review_photo_receipts (
 subject_id bigint NOT NULL REFERENCES discovery.review_photo_subjects(id),
 request_id uuid NOT NULL, actor_id bigint NOT NULL REFERENCES identity.people(id),
 command jsonb NOT NULL,resulting_revision bigint NOT NULL CHECK(resulting_revision>0),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(), PRIMARY KEY(subject_id,request_id)
);
INSERT INTO discovery.review_photo_subjects(store_review_id) SELECT id FROM discovery.store_reviews;
INSERT INTO discovery.review_photo_subjects(product_order_id,product_id) SELECT order_id,product_id FROM discovery.product_ratings;
INSERT INTO discovery.review_photos
 SELECT s.id,p.revision,p.candidate,p.candidate_text_revision,p.published,p.published_text_revision
 FROM discovery.store_review_photos p JOIN discovery.review_photo_subjects s ON s.store_review_id=p.review_id;
INSERT INTO discovery.review_photo_receipts(subject_id,request_id,actor_id,command,resulting_revision,created_at)
 SELECT s.id,r.request_id,r.actor_id,r.command,r.resulting_revision,r.created_at
 FROM discovery.store_review_photo_receipts r JOIN discovery.review_photo_subjects s ON s.store_review_id=r.review_id;

-- +goose StatementBegin
CREATE FUNCTION discovery.create_review_photo_subject() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF TG_TABLE_NAME='store_reviews' THEN
  INSERT INTO discovery.review_photo_subjects(store_review_id) VALUES(NEW.id);
 ELSE
  INSERT INTO discovery.review_photo_subjects(product_order_id,product_id) VALUES(NEW.order_id,NEW.product_id);
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.create_review_photo_subject() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION discovery.apply_review_photo(subject_id bigint,actor bigint,mode text,action text,request uuid,expected bigint,text_revision bigint,content bytea,note text,wanted bigint,publication bigint,moderatable boolean,consent boolean,current_revision bigint,active boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE p discovery.review_photos%ROWTYPE; receipt discovery.review_photo_receipts%ROWTYPE; cmd jsonb;
BEGIN
 PERFORM 1 FROM discovery.review_photo_subjects s WHERE s.id=subject_id FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO p FROM discovery.review_photos t WHERE t.subject_id=apply_review_photo.subject_id FOR UPDATE;
 IF NOT FOUND THEN p.revision:=0; END IF;
 IF action<>'read' THEN
  IF request IS NULL OR expected IS NULL OR expected<0 OR expected>=9223372036854775807
   OR text_revision IS NULL OR text_revision<1 OR action NOT IN ('upload','discard','remove','approve','reject')
   OR (mode='customer' AND action NOT IN ('upload','discard','remove'))
   OR (mode='operator' AND action NOT IN ('approve','reject','remove')) OR mode NOT IN ('customer','operator')
   OR (action='upload' AND (content IS NULL OR octet_length(content) NOT BETWEEN 16 AND 2097152))
   OR (action<>'upload' AND content IS NOT NULL)
   OR (mode='operator' AND (note IS NULL OR char_length(note) NOT BETWEEN 1 AND 500 OR note<>btrim(note) OR note ~ '[[:cntrl:]]'))
   OR (mode='customer' AND note IS NOT NULL)
   OR (action='upload' AND consent IS FALSE) THEN RETURN '400'::jsonb; END IF;
  cmd:=jsonb_build_object('action',action,'expected',expected,'textRevision',text_revision,
   'digest',CASE WHEN content IS NOT NULL THEN encode(sha256(content),'hex') END,'note',note);
  IF consent IS NOT NULL THEN cmd:=cmd||jsonb_build_object('consent',consent); END IF;
  SELECT * INTO receipt FROM discovery.review_photo_receipts r
   WHERE r.subject_id=apply_review_photo.subject_id AND r.request_id=request;
  IF FOUND THEN
   IF receipt.actor_id<>actor OR receipt.command<>cmd OR receipt.resulting_revision<>p.revision THEN RETURN '409'::jsonb; END IF;
  ELSE
   IF expected<>p.revision OR text_revision IS DISTINCT FROM current_revision OR NOT active OR action='upload' AND wanted IS NULL THEN RETURN '409'::jsonb; END IF;
   IF action IN ('approve','reject') AND (NOT moderatable OR p.candidate IS NULL
    OR p.candidate_text_revision IS DISTINCT FROM publication OR text_revision IS DISTINCT FROM wanted) THEN RETURN '409'::jsonb; END IF;
   IF action='discard' AND p.candidate IS NULL OR action='remove' AND p.published IS NULL
    THEN RETURN '409'::jsonb; END IF;
   INSERT INTO discovery.review_photos(subject_id) VALUES(apply_review_photo.subject_id) ON CONFLICT DO NOTHING;
   UPDATE discovery.review_photos t SET revision=t.revision+1,
    candidate=CASE WHEN action='upload' THEN content WHEN action IN ('discard','remove','approve','reject') THEN NULL ELSE t.candidate END,
    candidate_text_revision=CASE WHEN action='upload' THEN wanted WHEN action IN ('discard','remove','approve','reject') THEN NULL ELSE t.candidate_text_revision END,
    published=CASE WHEN action='approve' THEN p.candidate WHEN action='remove' THEN NULL ELSE t.published END,
    published_text_revision=CASE WHEN action='approve' THEN publication WHEN action='remove' THEN NULL ELSE t.published_text_revision END
    WHERE t.subject_id=apply_review_photo.subject_id RETURNING * INTO p;
   INSERT INTO discovery.review_photo_receipts(subject_id,request_id,actor_id,command,resulting_revision)
    VALUES(apply_review_photo.subject_id,request,actor,cmd,p.revision);
  END IF;
 END IF;
 RETURN jsonb_build_object('revision',p.revision::text,'candidate',p.candidate IS NOT NULL,
  'published',p.published IS NOT NULL AND p.published_text_revision IS NOT DISTINCT FROM publication,
  'canApprove',p.candidate IS NOT NULL AND moderatable AND p.candidate_text_revision IS NOT DISTINCT FROM publication);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.apply_review_photo(subject_id bigint,actor bigint,mode text,action text,request uuid,expected bigint,text_revision bigint,content bytea,note text,wanted bigint,publication bigint,moderatable boolean,consent boolean,current_revision bigint,active boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.review_photo(subject uuid,target bigint,mode text,action text,request uuid,expected bigint,text_revision bigint,content bytea,note text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; v discovery.store_reviews%ROWTYPE; sid bigint; result jsonb; wanted bigint;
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
 ELSE RETURN '400'::jsonb; END IF;
 IF v.id IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT id INTO sid FROM discovery.review_photo_subjects WHERE store_review_id=v.id;
 wanted:=CASE WHEN v.state='pending' THEN v.revision+1 WHEN v.state='published' THEN v.published_revision END;
 result:=discovery.apply_review_photo(sid,actor,mode,action,request,expected,text_revision,content,note,wanted,v.published_revision,v.state='published',NULL,v.revision,v.state NOT IN ('withdrawn','removed'));
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 RETURN result||jsonb_build_object('reviewId',v.id,'textRevision',v.revision::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_photo(subject uuid,target bigint,mode text,action text,request uuid,expected bigint,text_revision bigint,content bytea,note text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.review_photo(subject uuid,target bigint,mode text,action text,request uuid,expected bigint,text_revision bigint,content bytea,note text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.clean_review_photo() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.revision=OLD.revision AND NEW.published_revision IS NOT DISTINCT FROM OLD.published_revision THEN RETURN NEW; END IF;
 UPDATE discovery.review_photos p SET
  candidate=CASE WHEN (NEW.state='pending' AND p.candidate_text_revision=NEW.revision+1)
    OR (NEW.state='published' AND p.candidate_text_revision=NEW.published_revision) THEN p.candidate END,
  candidate_text_revision=CASE WHEN (NEW.state='pending' AND p.candidate_text_revision=NEW.revision+1)
    OR (NEW.state='published' AND p.candidate_text_revision=NEW.published_revision) THEN p.candidate_text_revision END,
  published=CASE WHEN p.published_text_revision=NEW.published_revision THEN p.published END,
  published_text_revision=CASE WHEN p.published_text_revision=NEW.published_revision THEN p.published_text_revision END,
  revision=p.revision+1
 FROM discovery.review_photo_subjects s WHERE p.subject_id=s.id AND s.store_review_id=NEW.id AND (
  (p.candidate IS NOT NULL AND NOT coalesce((NEW.state='pending' AND p.candidate_text_revision=NEW.revision+1)
    OR (NEW.state='published' AND p.candidate_text_revision=NEW.published_revision),false))
  OR (p.published IS NOT NULL AND p.published_text_revision IS DISTINCT FROM NEW.published_revision));
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.clean_review_photo() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.review_photo_image(subject uuid,target bigint,mode text,kind text) RETURNS bytea
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result bytea;
BEGIN
 IF mode='public' AND kind='published' THEN
  SELECT p.published INTO result FROM discovery.review_photos p JOIN discovery.review_photo_subjects s ON s.id=p.subject_id
   JOIN discovery.store_reviews v ON v.id=s.store_review_id JOIN discovery.store_ratings r ON r.order_id=v.order_id
   JOIN merchants.published_stores m ON m.id=r.store_id
   WHERE v.id=target AND v.published_body IS NOT NULL AND p.published_text_revision=v.published_revision;
  RETURN result;
 END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF mode='customer' THEN
  SELECT CASE WHEN kind='candidate' THEN p.candidate WHEN kind='published' AND p.published_text_revision=v.published_revision THEN p.published END
   INTO result FROM discovery.review_photos p JOIN discovery.review_photo_subjects s ON s.id=p.subject_id
   JOIN discovery.store_reviews v ON v.id=s.store_review_id JOIN discovery.store_ratings r ON r.order_id=v.order_id AND r.customer_id=actor
   WHERE v.order_id=target AND v.state NOT IN ('withdrawn','removed');
 ELSIF mode='operator' AND discovery.review_operator(subject)=actor THEN
  SELECT CASE WHEN kind='candidate' THEN p.candidate WHEN kind='published' AND p.published_text_revision=v.published_revision THEN p.published END
   INTO result FROM discovery.review_photos p JOIN discovery.review_photo_subjects s ON s.id=p.subject_id
   JOIN discovery.store_reviews v ON v.id=s.store_review_id WHERE v.id=target AND v.state NOT IN ('withdrawn','removed');
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_photo_image(subject uuid,target bigint,mode text,kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.review_photo_image(subject uuid,target bigint,mode text,kind text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION discovery.review_photo_queue(subject uuid,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF discovery.review_operator(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT v.id,r.store_id,v.published_body,v.revision,p.revision AS photo_revision
  FROM discovery.review_photos p JOIN discovery.review_photo_subjects s ON s.id=p.subject_id
  JOIN discovery.store_reviews v ON v.id=s.store_review_id JOIN discovery.store_ratings r ON r.order_id=v.order_id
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
  jsonb_build_object('hasPhoto',EXISTS(SELECT FROM discovery.review_photos p JOIN discovery.review_photo_subjects s ON s.id=p.subject_id
   WHERE s.store_review_id=v.id AND p.published IS NOT NULL AND p.published_text_revision=v.published_revision)) ORDER BY v.id DESC)
  FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) v),'[]'::jsonb),'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.public_reviews(target bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.public_reviews(target bigint,before_id bigint) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION discovery.review_photo_takedowns(subject uuid,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF discovery.review_operator(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH available AS (
  SELECT s.id AS cursor,v.id AS review_id,'store' AS kind,m.name AS title,v.revision AS text_revision,p.revision
  FROM discovery.review_photo_subjects s JOIN discovery.review_photos p ON p.subject_id=s.id
  JOIN discovery.store_reviews v ON v.id=s.store_review_id JOIN discovery.store_ratings r ON r.order_id=v.order_id
  JOIN merchants.stores m ON m.id=r.store_id
  WHERE v.published_body IS NOT NULL AND p.published IS NOT NULL AND p.published_text_revision=v.published_revision
  UNION ALL
  SELECT s.id,s.id,'product',c.title,r.revision,p.revision
  FROM discovery.review_photo_subjects s JOIN discovery.review_photos p ON p.subject_id=s.id
  JOIN discovery.product_ratings r ON r.order_id=s.product_order_id AND r.product_id=s.product_id
  JOIN catalog.products c ON c.id=s.product_id
  WHERE p.published IS NOT NULL AND p.published_text_revision=r.revision
 ), page AS MATERIALIZED (
  SELECT * FROM available WHERE before_id IS NULL OR cursor<before_id ORDER BY cursor DESC LIMIT 21
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
  'cursor',q.cursor,'reviewId',q.review_id,'kind',q.kind,'title',q.title,
  'revision',q.revision::text,'textRevision',q.text_revision::text) ORDER BY q.cursor DESC)
  FROM (SELECT * FROM page ORDER BY cursor DESC LIMIT 20) q),'[]'::jsonb),'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_photo_takedowns(subject uuid,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.review_photo_takedowns(subject uuid,before_id bigint) TO scope_runtime;

DROP TABLE discovery.store_review_photo_receipts;
DROP TABLE discovery.store_review_photos;

-- +goose StatementBegin
CREATE FUNCTION discovery.clean_product_review_photo() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.revision=OLD.revision THEN RETURN NEW; END IF;
 UPDATE discovery.review_photos p SET candidate=NULL,candidate_text_revision=NULL,
  published_text_revision=CASE WHEN p.published IS NOT NULL THEN NEW.revision END,revision=p.revision+1
 FROM discovery.review_photo_subjects s WHERE p.subject_id=s.id AND s.product_order_id=NEW.order_id AND s.product_id=NEW.product_id;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.clean_product_review_photo() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION discovery.product_review_photo(subject uuid,target bigint,product bigint,mode text,action text,request uuid,expected bigint,text_revision bigint,content bytea,note text,consent boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r discovery.product_ratings%ROWTYPE; sid bigint; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF mode='customer' THEN
  PERFORM 1 FROM commerce.orders WHERE id=target AND customer_person_id=actor AND status='completed' FOR SHARE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO r FROM discovery.product_ratings WHERE order_id=target AND product_id=product AND customer_id=actor FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT id INTO sid FROM discovery.review_photo_subjects WHERE product_order_id=target AND product_id=product;
 ELSIF mode='operator' THEN
  PERFORM 1 FROM operators.operators WHERE person_id=actor AND state='active' FOR SHARE;
  IF NOT FOUND OR discovery.review_operator(subject) IS DISTINCT FROM actor THEN RETURN '404'::jsonb; END IF;
  SELECT s.id INTO sid FROM discovery.review_photo_subjects s WHERE s.id=target AND s.product_id IS NOT NULL;
  IF sid IS NULL THEN RETURN '404'::jsonb; END IF;
  SELECT p.* INTO r FROM discovery.product_ratings p JOIN discovery.review_photo_subjects s
   ON s.product_order_id=p.order_id AND s.product_id=p.product_id WHERE s.id=sid FOR UPDATE OF p;
 ELSE RETURN '400'::jsonb;
 END IF;
 IF sid IS NULL THEN RETURN '404'::jsonb; END IF;
 IF action='upload' AND consent IS DISTINCT FROM true OR action<>'upload' AND consent IS NOT NULL THEN RETURN '400'::jsonb; END IF;
 result:=discovery.apply_review_photo(sid,actor,mode,action,request,expected,text_revision,content,note,r.revision,r.revision,true,consent,r.revision,true);
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 RETURN result||jsonb_build_object('reviewId',sid,'textRevision',r.revision::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.product_review_photo(subject uuid,target bigint,product bigint,mode text,action text,request uuid,expected bigint,text_revision bigint,content bytea,note text,consent boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.product_review_photo(subject uuid,target bigint,product bigint,mode text,action text,request uuid,expected bigint,text_revision bigint,content bytea,note text,consent boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.product_review_photo_image(subject uuid,target bigint,product bigint,mode text,kind text,expected bigint) RETURNS bytea LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result bytea;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF mode='customer' THEN
  SELECT CASE WHEN kind='candidate' AND (expected IS NULL OR p.revision=expected) THEN p.candidate
   WHEN kind='published' THEN p.published END INTO result
  FROM discovery.review_photos p JOIN discovery.review_photo_subjects s ON s.id=p.subject_id
  JOIN discovery.product_ratings r ON r.order_id=s.product_order_id AND r.product_id=s.product_id
  JOIN commerce.orders o ON o.id=r.order_id AND o.customer_person_id=actor AND o.status='completed'
  WHERE r.order_id=target AND r.product_id=product AND r.customer_id=actor;
 ELSIF mode='operator' AND discovery.review_operator(subject)=actor THEN
  SELECT CASE WHEN kind='candidate' AND p.revision=expected THEN p.candidate WHEN kind='published' AND p.revision=expected THEN p.published END
   INTO result FROM discovery.review_photos p JOIN discovery.review_photo_subjects s ON s.id=p.subject_id
   WHERE s.id=target AND s.product_id IS NOT NULL;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.product_review_photo_image(subject uuid,target bigint,product bigint,mode text,kind text,expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.product_review_photo_image(subject uuid,target bigint,product bigint,mode text,kind text,expected bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.product_review_photo_queue(subject uuid,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF discovery.review_operator(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT s.id,s.product_id,c.title,r.score,r.revision,p.revision AS photo_revision
  FROM discovery.review_photo_subjects s JOIN discovery.review_photos p ON p.subject_id=s.id
  JOIN catalog.products c ON c.id=s.product_id
  JOIN discovery.product_ratings r ON r.order_id=s.product_order_id AND r.product_id=s.product_id
  WHERE p.candidate IS NOT NULL AND p.candidate_text_revision=r.revision AND (before_id IS NULL OR s.id<before_id)
  ORDER BY s.id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
  'reviewId',q.id,'productId',q.product_id,'title',q.title,'score',q.score,'textRevision',q.revision::text,
  'revision',q.photo_revision::text) ORDER BY q.id DESC) FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) q),'[]'::jsonb),
  'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.product_review_photo_queue(subject uuid,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.product_review_photo_queue(subject uuid,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.public_product_review_photos(offer bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE product bigint; result jsonb;
BEGIN
 SELECT v.product_id INTO product FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id WHERE i.id=offer AND catalog.offer_publicly_visible(i.id);
 IF product IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT s.id,r.score FROM discovery.review_photo_subjects s JOIN discovery.review_photos p ON p.subject_id=s.id
  JOIN discovery.product_ratings r ON r.order_id=s.product_order_id AND r.product_id=s.product_id
  WHERE r.product_id=product AND p.published IS NOT NULL AND p.published_text_revision=r.revision
   AND (before_id IS NULL OR s.id<before_id) ORDER BY s.id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object('reviewId',q.id,'score',q.score)
  ORDER BY q.id DESC) FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) q),'[]'::jsonb),
  'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.public_product_review_photos(offer bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.public_product_review_photos(offer bigint,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.public_product_review_photo_image(offer bigint,target bigint) RETURNS bytea
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT p.published FROM discovery.review_photos p JOIN discovery.review_photo_subjects s ON s.id=p.subject_id
 JOIN discovery.product_ratings r ON r.order_id=s.product_order_id AND r.product_id=s.product_id
 JOIN catalog.store_items i ON i.id=offer JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.product_id=r.product_id
 WHERE s.id=target AND p.published_text_revision=r.revision AND catalog.offer_publicly_visible(i.id);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.public_product_review_photo_image(offer bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.public_product_review_photo_image(offer bigint,target bigint) TO scope_runtime;
