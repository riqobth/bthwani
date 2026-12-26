-- +goose Up
-- Bounded cross-store discovery projection of published marketplace offers.
-- Reuses the canonical per-store catalog.public_catalogue_with_pickup owner.
-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_public_offers()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(entry.offer ORDER BY (entry.offer->>'id')::bigint),'[]'::jsonb)
 FROM (
  SELECT store.id FROM merchants.published_stores store ORDER BY store.id LIMIT 100
 ) s
 CROSS JOIN LATERAL jsonb_array_elements(catalog.public_catalogue_with_pickup(s.id)) entry(offer);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.marketplace_public_offers() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.marketplace_public_offers() TO scope_runtime;
-- +goose Down
DROP FUNCTION catalog.marketplace_public_offers();
