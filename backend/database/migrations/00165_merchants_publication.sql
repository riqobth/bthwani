-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION merchants.create_draft(subject uuid, request_key uuid, display_name text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    merchant bigint;
    person bigint;
    result bigint;
BEGIN
    SELECT m.id, m.person_id INTO merchant, person
    FROM identity.identity_links AS l
    JOIN merchants.merchants AS m ON m.person_id = l.person_id
    WHERE l.provider_subject = subject AND m.state = 'active'
    FOR UPDATE OF m FOR SHARE OF l;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT d.store_id INTO result FROM merchants.store_drafts AS d
    JOIN merchants.store_owners AS o ON o.store_id = d.store_id
    JOIN identity.store_access_grants AS g ON g.store_id = d.store_id
    WHERE d.request_id = request_key AND o.merchant_id = merchant
      AND g.person_id = person AND g.revoked_at IS NULL AND d.original_name = display_name
    FOR SHARE OF o, g;
    IF FOUND THEN RETURN result; END IF;
    IF EXISTS (SELECT FROM merchants.store_drafts WHERE request_id = request_key) THEN
        RETURN -1;
    END IF;

    -- Existing imported IDs can be sparse, including the maximum safe ID.
    LOOP
        INSERT INTO merchants.stores (id, name)
        VALUES (nextval('merchants.store_ids'), display_name)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;
    INSERT INTO merchants.store_owners VALUES (result, merchant);
    INSERT INTO merchants.store_drafts VALUES (result, request_key, display_name);
    PERFORM identity.grant_initial_store_access(result,person);
    RETURN result;
EXCEPTION WHEN unique_violation THEN
    -- Concurrent use by a different Merchant rolls back all effects.
    RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.create_draft(subject uuid, request_key uuid, display_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.create_draft(subject uuid, request_key uuid, display_name text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.preview_store_area(subject uuid, target bigint, area bigint, proposed bigint[]) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE saved_revision bigint; active boolean; covered boolean; valid boolean;
BEGIN
 SELECT revision INTO saved_revision FROM merchants.owner_availability
 WHERE provider_subject=subject AND store_id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF area IS NULL OR area<1 OR area>9007199254740991 OR NOT merchants.valid_service_area_ids(proposed)
 THEN RETURN '400'::jsonb; END IF;
 SELECT EXISTS(SELECT FROM geography.active_service_areas WHERE service_area_id=area) INTO active;
 SELECT EXISTS(SELECT FROM merchants.store_service_areas s
  JOIN geography.active_service_areas a ON a.service_area_id=s.service_area_id
  WHERE s.store_id=target AND s.service_area_id=area) INTO covered;
 SELECT count(*)=cardinality(proposed) INTO valid
 FROM geography.active_service_areas WHERE service_area_id=ANY(proposed);
 RETURN jsonb_build_object('areaActive',active,'savedCovered',covered,
  'proposedCovered',active AND area=ANY(proposed),'proposalValid',valid,'revision',saved_revision::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.preview_store_area(subject uuid, target bigint, area bigint, proposed bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.preview_store_area(subject uuid, target bigint, area bigint, proposed bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    op_id bigint;
    current_draft merchants.store_drafts%ROWTYPE;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF decision='publish' AND NOT EXISTS(
      SELECT FROM merchants.store_drafts d JOIN merchants.discovery_categories c ON c.id=d.category_id AND c.active AND c.destination='stores'
      WHERE d.store_id=target FOR SHARE OF c
    ) THEN RETURN -1; END IF;

    IF decision NOT IN ('publish', 'return_to_draft') OR (decision = 'return_to_draft' AND btrim(note) = '') THEN
        RETURN -1;
    END IF;

    SELECT d.* INTO current_draft
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE d.store_id = target
    FOR UPDATE OF d;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_draft.revision <> expected THEN
        IF current_draft.revision - 1 = expected AND
           ((decision = 'publish' AND current_draft.stage = 'published') OR
            (decision = 'return_to_draft' AND current_draft.stage = 'draft')) AND
           current_draft.review_note = note
        THEN
            RETURN current_draft.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_draft.stage <> 'submitted' THEN
        RETURN -1;
    END IF;

    IF decision = 'publish' THEN
        UPDATE merchants.store_drafts
        SET stage = 'published', published_at = now(), review_note = note, revision = revision + 1
        WHERE store_id = target;
    ELSE
        UPDATE merchants.store_drafts
        SET stage = 'draft', published_at = NULL, review_note = note, revision = revision + 1
        WHERE store_id = target;
    END IF;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.save_categorized_draft(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE current_profile merchants.owner_drafts%ROWTYPE; category_active boolean;
BEGIN
 IF new_stage IS NULL OR new_stage NOT IN ('draft','submitted') OR
  (new_stage='submitted' AND (category IS NULL OR coalesce(btrim(new_city),'')='' OR coalesce(btrim(new_address),'')=''))
 THEN RETURN -1; END IF;
 IF NOT EXISTS(SELECT FROM merchants.owner_drafts WHERE provider_subject=subject AND id=target) THEN RETURN 0; END IF;
 IF category IS NOT NULL THEN
  SELECT active INTO category_active FROM merchants.discovery_categories WHERE id=category AND destination='stores' FOR SHARE;
  IF NOT FOUND THEN RETURN -1; END IF;
 END IF;
 SELECT * INTO current_profile FROM merchants.owner_drafts WHERE provider_subject=subject AND id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF expected IS NULL OR current_profile.revision<>expected THEN
  IF current_profile.revision-1=expected AND
   (current_profile.name,current_profile.city,current_profile.address,current_profile.category_id,current_profile.stage)
    IS NOT DISTINCT FROM (display_name,new_city,new_address,category,new_stage)
  THEN RETURN current_profile.revision; END IF;
  RETURN -1;
 END IF;
 IF category IS NOT NULL AND category_active IS DISTINCT FROM true AND
  (new_stage='submitted' OR current_profile.category_id IS DISTINCT FROM category) THEN RETURN -1; END IF;
 IF current_profile.stage='published' OR
  (current_profile.stage='submitted' AND (new_stage<>'draft' OR
   (current_profile.name,current_profile.city,current_profile.address,current_profile.category_id)
    IS DISTINCT FROM (display_name,new_city,new_address,category))) THEN RETURN -1; END IF;
 UPDATE merchants.stores SET name=display_name WHERE id=target;
 UPDATE merchants.store_drafts SET city=new_city,address=new_address,category_id=category,
  stage=new_stage,review_note='',revision=revision+1 WHERE store_id=target;
 RETURN expected+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.save_categorized_draft(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.save_categorized_draft(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.valid_service_area_ids(target bigint[]) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF target IS NULL OR cardinality(target) > 200 THEN
        RETURN false;
    END IF;
    IF EXISTS (
        SELECT 1 FROM unnest(target) AS x
        WHERE x IS NULL OR x < 1 OR x > 9007199254740991
    ) THEN
        RETURN false;
    END IF;
    RETURN (SELECT count(DISTINCT x) = cardinality(target) FROM unnest(target) AS x);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.valid_service_area_ids(target bigint[]) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.admit_merchant(actor_person bigint) RETURNS bigint
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result_id bigint;
BEGIN
    INSERT INTO merchants.merchants (id, person_id, state)
    VALUES (nextval('merchants.merchant_id_seq'::regclass), actor_person, 'pending')
    ON CONFLICT (person_id) DO NOTHING;
    SELECT id INTO result_id FROM merchants.merchants WHERE person_id=actor_person;
    RETURN result_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.admit_merchant(actor_person bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_merchant_admission(target_person bigint, new_state text) RETURNS bigint
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result_id bigint;
BEGIN
    INSERT INTO merchants.merchants (id,person_id,state)
    VALUES (nextval('merchants.merchant_id_seq'::regclass),target_person,new_state)
    ON CONFLICT (person_id) DO UPDATE SET state=EXCLUDED.state
    RETURNING id INTO result_id;
    RETURN result_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_merchant_admission(target_person bigint, new_state text) FROM PUBLIC;
