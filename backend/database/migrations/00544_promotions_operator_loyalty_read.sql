-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION promotions.read_operator_loyalty_account(subject uuid, p_scope text, p_store_id bigint, p_person_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    account promotions.loyalty_accounts;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'operator access denied' USING ERRCODE = '42501';
    END IF;
    IF p_scope IS NULL OR p_scope NOT IN ('platform', 'store')
       OR p_person_id IS NULL OR p_person_id NOT BETWEEN 1 AND 9007199254740991
       OR (p_scope = 'platform' AND p_store_id IS NOT NULL)
       OR (p_scope = 'store' AND (p_store_id IS NULL OR p_store_id NOT BETWEEN 1 AND 9007199254740991)) THEN
        RAISE EXCEPTION 'invalid loyalty account query' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO account FROM promotions.loyalty_accounts
    WHERE program_scope = p_scope
      AND COALESCE(store_id, 0) = COALESCE(p_store_id, 0)
      AND person_id = p_person_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'loyalty account not found' USING ERRCODE = 'P0002';
    END IF;
    RETURN promotions.loyalty_account_json(account);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.read_operator_loyalty_account(subject uuid, p_scope text, p_store_id bigint, p_person_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.read_operator_loyalty_account(subject uuid, p_scope text, p_store_id bigint, p_person_id bigint) TO scope_runtime;
