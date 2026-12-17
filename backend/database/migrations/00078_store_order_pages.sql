-- +goose Up
-- Restrict the working set before projecting lines, returns or delivery state.
-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_page_ids(subject uuid,target_store bigint,requested_state text,before_id bigint)
RETURNS bigint[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(array_agg(page.id ORDER BY page.id DESC),'{}'::bigint[])
    FROM (
        SELECT o.id FROM commerce.orders o
        WHERE o.store_id=target_store AND (before_id IS NULL OR o.id<before_id)
          AND EXISTS (
              SELECT 1 FROM merchants.store_owners so
              JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
              JOIN identity.identity_links l ON l.person_id=m.person_id
              JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=so.store_id AND g.revoked_at IS NULL
              WHERE so.store_id=target_store AND l.provider_subject=subject
          )
          AND CASE requested_state
            WHEN 'all' THEN true
            WHEN 'active' THEN o.status IN ('pending','accepted','ready')
            WHEN 'past' THEN o.status IN ('completed','cancelled','rejected')
            ELSE false END
        ORDER BY o.id DESC LIMIT 21
    ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.store_order_page_ids(uuid,bigint,text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.store_order_page_ids(uuid,bigint,text,bigint) TO scope_runtime;
