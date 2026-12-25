-- +goose Up
-- Existing requests retain their original identity. New requests require a
-- customer-scoped command key so a lost response cannot create a second one.
ALTER TABLE shopping.requests ADD COLUMN creation_key uuid;
ALTER TABLE shopping.requests ADD CONSTRAINT shopping_request_creation_key
    UNIQUE (customer_person_id, creation_key);
ALTER TABLE shopping.requests ADD CONSTRAINT shopping_request_creation_key_nonzero
    CHECK (creation_key IS NULL OR creation_key <> '00000000-0000-0000-0000-000000000000'::uuid);

-- +goose StatementBegin
CREATE FUNCTION shopping.create_request_once(
    subject uuid, target_key uuid, target_product_url text, target_options text, target_quantity bigint
) RETURNS TABLE(id bigint, state text, revision bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    customer_id bigint;
    existing shopping.requests;
BEGIN
    IF target_key IS NULL OR target_key = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RAISE EXCEPTION 'Request key required' USING ERRCODE='22023';
    END IF;
    SELECT l.person_id INTO customer_id FROM identity.identity_links l
    WHERE l.provider_subject=subject;
    IF customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501';
    END IF;
    INSERT INTO shopping.requests(customer_person_id,creation_key,product_url,options_text,quantity)
    VALUES(customer_id,target_key,target_product_url,coalesce(target_options,''),target_quantity)
    ON CONFLICT ON CONSTRAINT shopping_request_creation_key DO NOTHING
    RETURNING * INTO existing;
    IF NOT FOUND THEN
        -- A concurrent insertion waits at the unique constraint. This separate
        -- statement reads the committed winner under READ COMMITTED.
        SELECT r.* INTO STRICT existing FROM shopping.requests r
        WHERE r.customer_person_id=customer_id AND r.creation_key=target_key;
        IF existing.product_url IS DISTINCT FROM target_product_url
          OR existing.options_text IS DISTINCT FROM coalesce(target_options,'')
          OR existing.quantity IS DISTINCT FROM target_quantity THEN
            RAISE EXCEPTION 'Request key has different input' USING ERRCODE='PT409';
        END IF;
    END IF;
    RETURN QUERY SELECT existing.id,existing.state,existing.revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.create_request_once(uuid,uuid,text,text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.create_request_once(uuid,uuid,text,text,bigint) TO scope_runtime;
REVOKE EXECUTE ON FUNCTION shopping.create_request(uuid,text,text,bigint) FROM scope_runtime;
