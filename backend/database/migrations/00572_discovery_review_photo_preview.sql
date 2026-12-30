-- +goose Up
DROP FUNCTION discovery.review_photo_image(uuid,bigint,text,text);

-- +goose StatementBegin
CREATE FUNCTION discovery.review_photo_image(subject uuid,target bigint,mode text,kind text,expected bigint) RETURNS bytea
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
   JOIN discovery.store_reviews v ON v.id=s.store_review_id WHERE p.revision=expected AND v.id=target AND v.state NOT IN ('withdrawn','removed');
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.review_photo_image(subject uuid,target bigint,mode text,kind text,expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.review_photo_image(subject uuid,target bigint,mode text,kind text,expected bigint) TO scope_runtime;
