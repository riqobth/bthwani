-- +goose Up
ALTER TABLE merchants.store_branches ADD COLUMN pickup_public boolean NOT NULL DEFAULT false;

CREATE OR REPLACE VIEW merchants.branch_directory AS
    SELECT b.store_id, b.id, jsonb_build_object(
      'id', b.id, 'storeId', b.store_id, 'name', b.name, 'address', b.address,
      'serviceAreaId', b.service_area_id, 'serviceAreaName', sa.name, 'cityName', c.name,
      'enabled', b.enabled, 'pickupPublic', b.pickup_public, 'areaActive', sa.active AND c.active, 'revision', b.revision::text
    ) AS detail
    FROM merchants.store_branches b
    JOIN geography.service_areas sa ON sa.id=b.service_area_id
    JOIN geography.cities c ON c.id=sa.city_id;

-- +goose StatementBegin
CREATE FUNCTION merchants.save_pickup_branch(subject uuid, target bigint, branch uuid, expected bigint,
    branch_name text, street text, area bigint, requested_enabled boolean, publish_pickup boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION merchants.save_pickup_branch(uuid,bigint,uuid,bigint,text,text,bigint,boolean,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.save_pickup_branch(uuid,bigint,uuid,bigint,text,text,bigint,boolean,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.save_store_branch(subject uuid,target bigint,branch uuid,expected bigint,
    branch_name text,street text,area bigint,requested_enabled boolean)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT merchants.save_pickup_branch(subject,target,branch,expected,branch_name,street,area,requested_enabled,NULL);
$$;
-- +goose StatementEnd

CREATE VIEW merchants.available_pickup_branches AS
    SELECT b.store_id,b.id,jsonb_build_object(
      'branchId',b.id,'revision',b.revision::text,'name',b.name,'address',b.address,
      'cityName',c.name,'serviceAreaName',sa.name) AS location
    FROM merchants.store_branches b
    JOIN geography.service_areas sa ON sa.id=b.service_area_id AND sa.active
    JOIN geography.cities c ON c.id=sa.city_id AND c.active
    WHERE b.enabled AND b.pickup_public;
REVOKE ALL ON merchants.available_pickup_branches FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.public_pickup_locations(target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(p.location ORDER BY p.location->>'name',p.id),'[]'::jsonb)
    FROM merchants.available_pickup_branches p
    JOIN merchants.published_stores s ON s.id=p.store_id AND s.pickup_enabled
    WHERE p.store_id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.public_pickup_locations(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.public_pickup_locations(bigint) TO scope_runtime;

CREATE TABLE commerce.order_pickup_locations (
    order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
    location jsonb NOT NULL CHECK (jsonb_typeof(location)='object')
);
REVOKE ALL ON commerce.order_pickup_locations FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_pickup(
    subject uuid,target_store bigint,request_key uuid,item_ids bigint[],quantities integer[],
    handover_method text,service_area_id bigint,delivery_address text,recipient_name text,
    requested_source text, pickup_branch uuid, pickup_revision bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE existing_order bigint; result bigint; pickup jsonb;
BEGIN
    IF (pickup_branch IS NULL) <> (pickup_revision IS NULL)
       OR (pickup_branch IS NOT NULL AND (handover_method IS DISTINCT FROM 'pickup' OR pickup_revision<1)) THEN RETURN -2; END IF;
    PERFORM 1 FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    existing_order := commerce.customer_order_request(subject,request_key);
    IF existing_order>0 THEN
        SELECT location INTO pickup FROM commerce.order_pickup_locations WHERE order_id=existing_order;
        IF (pickup->>'branchId') IS DISTINCT FROM pickup_branch::text
           OR (pickup->>'revision') IS DISTINCT FROM pickup_revision::text THEN RETURN -1; END IF;
    ELSIF pickup_branch IS NOT NULL THEN
        -- Pin the explicitly reviewed physical destination until the order
        -- owner commits its ordinary stock reservation.
        PERFORM 1 FROM merchants.store_branches b
        JOIN geography.service_areas sa ON sa.id=b.service_area_id AND sa.active
        JOIN geography.cities c ON c.id=sa.city_id AND c.active
        WHERE b.store_id=target_store AND b.id=pickup_branch AND b.enabled AND b.pickup_public
          AND b.revision=pickup_revision FOR SHARE OF b,sa,c;
        IF NOT FOUND THEN RETURN -1; END IF;
        SELECT location INTO pickup FROM merchants.available_pickup_branches
        WHERE store_id=target_store AND id=pickup_branch;
        IF NOT FOUND THEN RETURN -1; END IF;
    END IF;
    result := commerce.create_order_with_delivery_source(subject,target_store,request_key,item_ids,quantities,
        handover_method,service_area_id,delivery_address,recipient_name,requested_source);
    IF result>0 AND existing_order<=0 AND pickup IS NOT NULL THEN
        INSERT INTO commerce.order_pickup_locations(order_id,location) VALUES(result,pickup);
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_pickup(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.create_order_with_pickup(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint) TO scope_runtime;

CREATE OR REPLACE VIEW commerce.customer_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'')::text AS delivery_status,
           CASE
             WHEN o.total_minor = 0 THEN 'not_required'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_release:' || o.id::text) THEN 'released'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_settle:' || o.id::text) THEN 'settled'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || o.id::text) THEN 'held'
             ELSE 'unpaid'
           END AS payment_status,
           o.handover_method, o.delivery_service_area_id, o.delivery_city_name,
           o.delivery_service_area_name, o.delivery_address, o.recipient_name,
           o.delivery_source, pl.location AS pickup_location
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id
    LEFT JOIN commerce.order_pickup_locations pl ON pl.order_id=o.id;

CREATE OR REPLACE VIEW commerce.store_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'')::text AS delivery_status,
           o.handover_method, o.delivery_service_area_id, o.delivery_city_name,
           o.delivery_service_area_name, o.delivery_address, o.recipient_name,
           o.delivery_source, pl.location AS pickup_location
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id
    LEFT JOIN commerce.order_pickup_locations pl ON pl.order_id=o.id;


-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.active_checkout_attempt(subject uuid, include_handover boolean)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT COALESCE((
        SELECT CASE WHEN include_handover THEN a.reviewed_body
                    ELSE a.reviewed_body - 'handoverMethod' - 'deliveryDestination' - 'deliverySource' - 'pickupSelection' END
        FROM commerce.checkout_attempts a
        JOIN identity.identity_links l ON l.person_id = a.customer_person_id
        WHERE l.provider_subject = subject AND NOT a.closed
        ORDER BY a.request_id LIMIT 1
    ), 'null'::jsonb);
$$;
-- +goose StatementEnd
