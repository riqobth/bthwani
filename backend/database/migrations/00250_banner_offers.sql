-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION content.eligible_published_banners()
RETURNS SETOF content.banners LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT b.* FROM content.banners b WHERE b.status='published'
  AND (b.starts_at IS NULL OR b.starts_at<=statement_timestamp())
  AND (b.ends_at IS NULL OR b.ends_at>statement_timestamp())
  AND (b.target_route !~ '^store:' OR EXISTS (
   SELECT FROM merchants.published_stores s WHERE b.target_route='store:'||s.id::text));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.eligible_published_banners() FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.list_published_banners()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce((SELECT jsonb_agg(content.banner_json(sub) ORDER BY sub.sort_order,sub.id DESC)
  FROM (SELECT * FROM content.eligible_published_banners() ORDER BY sort_order,id DESC LIMIT 12) sub),'[]'::jsonb);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.public_banner_image(target bigint, version text)
RETURNS bytea LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT h.image FROM (
  SELECT * FROM content.banner_image_history WHERE banner_id=target ORDER BY banner_revision DESC LIMIT 1
 ) h WHERE h.digest=version AND version<>'' AND EXISTS(
  SELECT FROM content.eligible_published_banners() b WHERE b.id=target
 );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION content.public_banner_page(before_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(content.banner_json(sub) ORDER BY sub.id DESC),'[]'::jsonb)
 FROM (SELECT b.* FROM content.eligible_published_banners() b
  WHERE (before_id=0 OR b.id<before_id) AND coalesce((SELECT h.digest FROM content.banner_image_history h WHERE h.banner_id=b.id ORDER BY h.banner_revision DESC LIMIT 1),'')<>''
  ORDER BY b.id DESC LIMIT 25) sub;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.public_banner_page(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION content.public_banner_page(bigint) TO scope_runtime;
-- +goose Down
-- Preserve publication history for forward recovery.
