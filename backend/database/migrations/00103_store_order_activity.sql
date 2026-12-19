-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_activity(subject uuid,target_store bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object(
        'storeId',target_store,'from',statement_timestamp()-interval '168 hours',
        'until',statement_timestamp(),'counts',jsonb_build_object(
            'pending',count(*) FILTER (WHERE o.status='pending'),
            'accepted',count(*) FILTER (WHERE o.status='accepted'),
            'ready',count(*) FILTER (WHERE o.status='ready'),
            'completed',count(*) FILTER (WHERE o.status='completed'),
            'cancelled',count(*) FILTER (WHERE o.status='cancelled'),
            'rejected',count(*) FILTER (WHERE o.status='rejected')))
    FROM commerce.orders o
    WHERE o.store_id=target_store AND o.created_at>=statement_timestamp()-interval '168 hours'
      AND o.created_at<statement_timestamp()
      AND EXISTS (
        SELECT 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
        JOIN identity.identity_links l ON l.person_id=m.person_id
        JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=so.store_id AND g.revoked_at IS NULL
        WHERE so.store_id=target_store AND l.provider_subject=subject
      )
    HAVING EXISTS (
        SELECT 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
        JOIN identity.identity_links l ON l.person_id=m.person_id
        JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=so.store_id AND g.revoked_at IS NULL
        WHERE so.store_id=target_store AND l.provider_subject=subject
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.store_order_activity(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.store_order_activity(uuid,bigint) TO scope_runtime;
