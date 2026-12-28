-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.save_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE person bigint; target_store text := reviewed->>'storeId'; existing commerce.checkout_attempts%ROWTYPE;
BEGIN
    IF target_store IS NULL OR target_store !~ '^[1-9][0-9]{0,15}$' THEN RETURN -1; END IF;
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    SELECT * INTO existing FROM commerce.checkout_attempts WHERE request_id=request_key;
    IF FOUND THEN
        IF existing.customer_person_id=person AND NOT existing.closed AND existing.reviewed_body=reviewed THEN RETURN 1; END IF;
        RETURN -1;
    END IF;
    -- Source attribution is optional and never authorizes a discount. A new
    -- attempt may only attach a campaign currently public for this Store.
    -- Existing attempts retain their original source during historical replay.
    IF reviewed ? 'campaignId' THEN
        IF jsonb_typeof(reviewed->'campaignId') IS DISTINCT FROM 'number'
           OR (reviewed->>'campaignId') !~ '^[1-9][0-9]{0,15}$' THEN RETURN -1; END IF;
        IF promotions.public_campaign_detail(target_store::bigint, (reviewed->>'campaignId')::bigint, false) IS NULL
        THEN RETURN -1; END IF;
    END IF;
    IF EXISTS(SELECT FROM commerce.checkout_attempts WHERE customer_person_id=person AND NOT closed
                  AND (reviewed_body->>'storeId'=target_store OR reviewed_body->>'storeId' IS NULL))
       OR (SELECT count(*) FROM commerce.checkout_attempts WHERE customer_person_id=person AND NOT closed)>=20
       OR EXISTS(SELECT FROM commerce.orders WHERE request_id=request_key) THEN RETURN -1; END IF;
    INSERT INTO commerce.checkout_attempts(request_id,customer_person_id,reviewed_body)
    VALUES(request_key,person,reviewed);
    RETURN 1;
EXCEPTION WHEN unique_violation THEN RETURN -1;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.save_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.save_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) TO scope_runtime;
