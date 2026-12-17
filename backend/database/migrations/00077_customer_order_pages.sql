-- +goose Up
-- Select at most one extra owned ID before projecting lines or payment state.
-- A cutoff is a value rather than an authorization lookup or row reference.
-- +goose StatementBegin
CREATE FUNCTION commerce.customer_order_page_ids(subject uuid,requested_state text,before_id bigint)
RETURNS bigint[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(array_agg(page.id ORDER BY page.id DESC),'{}'::bigint[])
    FROM (
        SELECT o.id FROM identity.identity_links l
        JOIN commerce.orders o ON o.customer_person_id=l.person_id
        WHERE l.provider_subject=subject
          AND (before_id IS NULL OR o.id<before_id)
          AND CASE requested_state
            WHEN 'all' THEN true
            WHEN 'active' THEN o.status IN ('pending','accepted','ready')
            WHEN 'past' THEN o.status IN ('completed','cancelled','rejected')
            ELSE false END
        ORDER BY o.id DESC LIMIT 21
    ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.customer_order_page_ids(uuid,text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.customer_order_page_ids(uuid,text,bigint) TO scope_runtime;
