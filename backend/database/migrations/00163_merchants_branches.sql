-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION merchants.branch_pickup_listed(enabled boolean, public_address boolean, area_active boolean) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(enabled AND public_address AND area_active,false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.branch_pickup_listed(enabled boolean, public_address boolean, area_active boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.list_store_branches(subject uuid, target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT (SELECT coalesce(jsonb_agg(b.detail ORDER BY b.detail->>'name',b.id),'[]'::jsonb)
            FROM merchants.branch_directory b WHERE b.store_id=o.store_id)
    FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
    WHERE o.store_id=target AND l.provider_subject=subject;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.list_store_branches(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.list_store_branches(subject uuid, target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.preview_branch_pickup(subject uuid, target bigint, branch uuid, area bigint, enabled boolean, public_address boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE pickup boolean; published boolean; active boolean; listed boolean; revision bigint;
BEGIN
 SELECT pickup_enabled INTO pickup FROM merchants.owner_availability
 WHERE provider_subject=subject AND store_id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF branch IS NULL OR branch='00000000-0000-0000-0000-000000000000'::uuid
  OR area IS NULL OR area<1 OR area>9007199254740991 OR enabled IS NULL OR public_address IS NULL
 THEN RETURN '400'::jsonb; END IF;
 SELECT EXISTS(SELECT FROM merchants.published_stores WHERE id=target) INTO published;
 SELECT EXISTS(SELECT FROM geography.active_service_areas WHERE service_area_id=area) INTO active;
 SELECT b.revision INTO revision FROM merchants.store_branches b WHERE b.store_id=target AND b.id=branch;
 SELECT EXISTS(SELECT FROM merchants.available_pickup_branches b
  WHERE b.store_id=target AND b.id=branch AND published AND pickup) INTO listed;
 RETURN jsonb_build_object('storePublished',published,'pickupEnabled',pickup,'areaActive',active,
  'savedListed',listed,'proposedListed',published AND pickup AND merchants.branch_pickup_listed(enabled,public_address,active),
  'revision',coalesce(revision,0)::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.preview_branch_pickup(subject uuid, target bigint, branch uuid, area bigint, enabled boolean, public_address boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.preview_branch_pickup(subject uuid, target bigint, branch uuid, area bigint, enabled boolean, public_address boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.public_pickup_locations(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(p.location ORDER BY p.location->>'name',p.id),'[]'::jsonb)
 FROM merchants.available_pickup_branches p
 JOIN merchants.published_stores s ON s.id=p.store_id AND s.pickup_enabled
 WHERE p.store_id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.public_pickup_locations(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.public_pickup_locations(target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.save_pickup_branch(subject uuid, target bigint, branch uuid, expected bigint, branch_name text, street text, area bigint, requested_enabled boolean, publish_pickup boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE prior merchants.store_branches%ROWTYPE; effective_public boolean;
BEGIN
    IF branch IS NULL OR branch='00000000-0000-0000-0000-000000000000'::uuid OR expected IS NULL OR expected<0 OR
       branch_name IS NULL OR char_length(branch_name) NOT BETWEEN 1 AND 100 OR branch_name<>btrim(branch_name) OR branch_name ~ '[[:cntrl:]]' OR
       street IS NULL OR char_length(street) NOT BETWEEN 1 AND 240 OR street<>btrim(street) OR street ~ '[[:cntrl:]]' OR
       area IS NULL OR requested_enabled IS NULL THEN
        RETURN '400'::jsonb;
    END IF;

    -- Serialize writers for the bounded directory and retain current owner,
    -- grant and merchant admission until the change commits.
    PERFORM 1 FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
    WHERE o.store_id=target AND l.provider_subject=subject
    FOR UPDATE OF o FOR SHARE OF m,l,g;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO prior FROM merchants.store_branches WHERE store_id=target AND id=branch;
    effective_public := coalesce(publish_pickup, prior.pickup_public, false);
    IF FOUND THEN
        IF prior.pickup_public=effective_public AND prior.name=branch_name AND prior.address=street AND prior.service_area_id=area AND prior.enabled=requested_enabled
           AND (prior.revision=expected OR prior.revision-1=expected) THEN
            RETURN (SELECT detail FROM merchants.branch_directory WHERE store_id=target AND id=branch);
        END IF;
        IF prior.revision<>expected OR prior.revision=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
    ELSIF expected<>0 THEN
        RETURN '404'::jsonb;
    ELSIF (SELECT count(*) FROM merchants.store_branches WHERE store_id=target)>=30 THEN
        RETURN '409'::jsonb;
    END IF;

    -- Moving to a new area or switching the branch on requires a currently
    -- active geography. Deactivation and preservation of the saved address
    -- remain possible after an Operator retires its geography.
    IF prior.id IS NOT NULL AND (prior.service_area_id<>area OR prior.address<>street)
       AND EXISTS (SELECT FROM inventory.stock s WHERE s.branch_store_id=target AND s.branch_id=branch
          AND (s.available_qty>0 OR EXISTS (SELECT FROM inventory.reservations r WHERE r.stock_id=s.id AND r.state='held')))
    THEN RETURN '409'::jsonb; END IF;

    IF prior.id IS NULL OR prior.service_area_id<>area OR (requested_enabled AND NOT prior.enabled) OR (effective_public AND NOT prior.pickup_public) THEN
        PERFORM 1 FROM geography.service_areas sa JOIN geography.cities c ON c.id=sa.city_id
        WHERE sa.id=area AND sa.active AND c.active FOR SHARE OF sa,c;
        IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
    END IF;

    IF EXISTS (SELECT FROM merchants.store_branches b
        WHERE b.store_id=target AND b.id<>branch AND b.service_area_id=area AND lower(b.address)=lower(street)) THEN
        RETURN '409'::jsonb;
    END IF;
    INSERT INTO merchants.store_branches (store_id,id,name,address,service_area_id,enabled,pickup_public)
    VALUES (target,branch,branch_name,street,area,requested_enabled,effective_public)
    ON CONFLICT (store_id,id) DO UPDATE SET name=excluded.name,address=excluded.address,
        service_area_id=excluded.service_area_id,enabled=excluded.enabled,pickup_public=excluded.pickup_public,
        revision=store_branches.revision+1;
    RETURN (SELECT detail FROM merchants.branch_directory WHERE store_id=target AND id=branch);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.save_pickup_branch(subject uuid, target bigint, branch uuid, expected bigint, branch_name text, street text, area bigint, requested_enabled boolean, publish_pickup boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.save_pickup_branch(subject uuid, target bigint, branch uuid, expected bigint, branch_name text, street text, area bigint, requested_enabled boolean, publish_pickup boolean) TO scope_runtime;
