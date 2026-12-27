-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION operators.set_captain_state(operator_subject uuid, target_person bigint, is_active boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    op_id bigint;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF is_active IS NULL THEN
        RETURN -3;
    END IF;

    PERFORM 1 FROM identity.people WHERE id = target_person FOR KEY SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    INSERT INTO fulfillment.captains (person_id, active, available_until)
    VALUES (target_person, is_active, NULL)
    ON CONFLICT (person_id) DO UPDATE
        SET active = EXCLUDED.active,
        application_pending = false,
            available_until = CASE WHEN EXCLUDED.active THEN fulfillment.captains.available_until ELSE NULL END;
    RETURN target_person;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION operators.set_captain_state(operator_subject uuid, target_person bigint, is_active boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION operators.set_captain_state(operator_subject uuid, target_person bigint, is_active boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION operators.set_merchant_state(operator_subject uuid, target_person bigint, new_state text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    op_id bigint;
    result_id bigint;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF new_state IS NULL OR new_state NOT IN ('pending', 'active', 'suspended') THEN
        RETURN -3;
    END IF;

    PERFORM 1 FROM identity.people WHERE id = target_person FOR KEY SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT m.id INTO result_id
    FROM merchants.merchants m
    WHERE m.person_id = target_person
    FOR UPDATE;
    IF FOUND THEN
        UPDATE merchants.merchants SET state = new_state WHERE id = result_id;
        RETURN result_id;
    END IF;

    INSERT INTO merchants.merchants (id, person_id, state)
    VALUES (nextval('merchants.merchant_id_seq'::regclass), target_person, new_state)
    RETURNING id INTO result_id;
    RETURN result_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION operators.set_merchant_state(operator_subject uuid, target_person bigint, new_state text) FROM PUBLIC;
GRANT ALL ON FUNCTION operators.set_merchant_state(operator_subject uuid, target_person bigint, new_state text) TO scope_runtime;

CREATE VIEW operators.captain_accounts AS
 SELECT person_id,
    active
   FROM fulfillment.captains;
GRANT SELECT ON TABLE operators.captain_accounts TO scope_runtime;

CREATE VIEW operators.merchant_accounts AS
 SELECT id,
    person_id,
    state
   FROM merchants.merchants;
GRANT SELECT ON TABLE operators.merchant_accounts TO scope_runtime;

CREATE VIEW operators.reviewable_stores AS
 SELECT s.id,
    s.name,
    d.city,
    d.address,
    COALESCE(c.name_ar, ''::text) AS activity,
    d.stage,
    d.revision,
    d.review_note,
    d.category_id
   FROM ((((merchants.store_drafts d
     JOIN merchants.stores s ON ((s.id = d.store_id)))
     JOIN merchants.store_owners o ON ((o.store_id = s.id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     LEFT JOIN merchants.discovery_categories c ON ((c.id = d.category_id)));
GRANT SELECT ON TABLE operators.reviewable_stores TO scope_runtime;

CREATE VIEW operators.submitted_stores AS
 SELECT s.id,
    s.name,
    d.city,
    d.address,
    COALESCE(c.name_ar, ''::text) AS activity,
    d.stage,
    d.revision,
    d.review_note,
    d.category_id
   FROM ((((merchants.store_drafts d
     JOIN merchants.stores s ON ((s.id = d.store_id)))
     JOIN merchants.store_owners o ON ((o.store_id = s.id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     LEFT JOIN merchants.discovery_categories c ON ((c.id = d.category_id)))
  WHERE (d.stage = 'submitted'::text);
GRANT SELECT ON TABLE operators.submitted_stores TO scope_runtime;
