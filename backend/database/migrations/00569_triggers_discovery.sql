-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION discovery.set_review_publication_revision() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.published_body IS NULL THEN NEW.published_revision:=NULL;
 ELSIF NEW.state='published' AND OLD.state='pending' AND NEW.revision=OLD.revision+1 THEN
  NEW.published_revision:=NEW.revision;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.set_review_publication_revision() FROM PUBLIC;
CREATE TRIGGER set_review_publication_revision BEFORE UPDATE ON discovery.store_reviews
 FOR EACH ROW EXECUTE FUNCTION discovery.set_review_publication_revision();

-- +goose StatementBegin
CREATE FUNCTION discovery.clean_review_photo() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.revision=OLD.revision AND NEW.published_revision IS NOT DISTINCT FROM OLD.published_revision THEN RETURN NEW; END IF;
 UPDATE discovery.store_review_photos p SET
  candidate=CASE WHEN (NEW.state='pending' AND p.candidate_text_revision=NEW.revision+1)
    OR (NEW.state='published' AND p.candidate_text_revision=NEW.published_revision) THEN p.candidate END,
  candidate_text_revision=CASE WHEN (NEW.state='pending' AND p.candidate_text_revision=NEW.revision+1)
    OR (NEW.state='published' AND p.candidate_text_revision=NEW.published_revision) THEN p.candidate_text_revision END,
  published=CASE WHEN p.published_text_revision=NEW.published_revision THEN p.published END,
  published_text_revision=CASE WHEN p.published_text_revision=NEW.published_revision THEN p.published_text_revision END,
  revision=p.revision+1
 WHERE p.review_id=NEW.id AND (
  (p.candidate IS NOT NULL AND NOT coalesce((NEW.state='pending' AND p.candidate_text_revision=NEW.revision+1)
    OR (NEW.state='published' AND p.candidate_text_revision=NEW.published_revision),false))
  OR (p.published IS NOT NULL AND p.published_text_revision IS DISTINCT FROM NEW.published_revision));
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.clean_review_photo() FROM PUBLIC;
CREATE TRIGGER clean_review_photo AFTER UPDATE ON discovery.store_reviews
 FOR EACH ROW EXECUTE FUNCTION discovery.clean_review_photo();
