-- +goose Up
-- Content serializes publication and checkout using the same Store lock.
-- A separate statement after acquiring it observes the committed publication.
-- +goose StatementBegin
CREATE FUNCTION content.lock_store_order_policies(target bigint) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 PERFORM pg_advisory_xact_lock_shared(hashtextextended('content.store-pages:'||target::text,0));
 SELECT coalesce(jsonb_agg(content.store_page_json(e) ORDER BY e.kind),'[]'::jsonb) INTO result
 FROM (SELECT DISTINCT ON (kind) * FROM content.store_page_events
       WHERE store_id=target AND kind IN ('returns','warranty','privacy','terms')
       ORDER BY kind,revision DESC) e WHERE e.status='published';
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.lock_store_order_policies(target bigint) FROM PUBLIC;
