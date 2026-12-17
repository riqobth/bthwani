-- +goose Up
-- Physical branch records are private until the Store explicitly adopts a
-- branch in fulfillment. Do not infer locations for old offers or orders.
CREATE TABLE merchants.store_branches (
    store_id bigint NOT NULL REFERENCES merchants.store_owners(store_id),
    id uuid NOT NULL CHECK (id <> '00000000-0000-0000-0000-000000000000'::uuid),
    name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 100 AND name=btrim(name) AND name !~ '[[:cntrl:]]'),
    address text NOT NULL CHECK (char_length(address) BETWEEN 1 AND 240 AND address=btrim(address) AND address !~ '[[:cntrl:]]'),
    service_area_id bigint NOT NULL REFERENCES geography.service_areas(id),
    enabled boolean NOT NULL,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (store_id,id)
);
CREATE UNIQUE INDEX store_branch_site ON merchants.store_branches (store_id,service_area_id,lower(address));
REVOKE ALL ON merchants.store_branches FROM PUBLIC, scope_runtime;

CREATE VIEW merchants.branch_directory AS
    SELECT b.store_id, b.id, jsonb_build_object(
      'id', b.id, 'storeId', b.store_id, 'name', b.name, 'address', b.address,
      'serviceAreaId', b.service_area_id, 'serviceAreaName', sa.name, 'cityName', c.name,
      'enabled', b.enabled, 'areaActive', sa.active AND c.active, 'revision', b.revision::text
    ) AS detail
    FROM merchants.store_branches b
    JOIN geography.service_areas sa ON sa.id=b.service_area_id
    JOIN geography.cities c ON c.id=sa.city_id;
REVOKE ALL ON merchants.branch_directory FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.list_store_branches(subject uuid, target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT (SELECT coalesce(jsonb_agg(b.detail ORDER BY b.detail->>'name',b.id),'[]'::jsonb)
            FROM merchants.branch_directory b WHERE b.store_id=o.store_id)
    FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
    WHERE o.store_id=target AND l.provider_subject=subject;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.save_store_branch(subject uuid, target bigint, branch uuid, expected bigint,
    branch_name text, street text, area bigint, requested_enabled boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE prior merchants.store_branches%ROWTYPE;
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
    IF FOUND THEN
        IF prior.name=branch_name AND prior.address=street AND prior.service_area_id=area AND prior.enabled=requested_enabled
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
    IF prior.id IS NULL OR prior.service_area_id<>area OR (requested_enabled AND NOT prior.enabled) THEN
        PERFORM 1 FROM geography.service_areas sa JOIN geography.cities c ON c.id=sa.city_id
        WHERE sa.id=area AND sa.active AND c.active FOR SHARE OF sa,c;
        IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
    END IF;

    IF EXISTS (SELECT FROM merchants.store_branches b
        WHERE b.store_id=target AND b.id<>branch AND b.service_area_id=area AND lower(b.address)=lower(street)) THEN
        RETURN '409'::jsonb;
    END IF;
    INSERT INTO merchants.store_branches (store_id,id,name,address,service_area_id,enabled)
    VALUES (target,branch,branch_name,street,area,requested_enabled)
    ON CONFLICT (store_id,id) DO UPDATE SET name=excluded.name,address=excluded.address,
        service_area_id=excluded.service_area_id,enabled=excluded.enabled,
        revision=store_branches.revision+1;
    RETURN (SELECT detail FROM merchants.branch_directory WHERE store_id=target AND id=branch);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.list_store_branches(uuid,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION merchants.save_store_branch(uuid,bigint,uuid,bigint,text,text,bigint,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.list_store_branches(uuid,bigint) TO scope_runtime;
GRANT EXECUTE ON FUNCTION merchants.save_store_branch(uuid,bigint,uuid,bigint,text,text,bigint,boolean) TO scope_runtime;
