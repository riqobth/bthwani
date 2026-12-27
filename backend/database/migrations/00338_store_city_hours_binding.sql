-- +goose Up
-- A Store explicitly selects the canonical city governing its platform hours.
ALTER TABLE merchants.store_availability
    ADD COLUMN platform_city_id bigint REFERENCES geography.cities(id),
    ADD CONSTRAINT store_platform_city_safe_id CHECK (platform_city_id BETWEEN 1 AND 9007199254740991);
-- The runtime writes city schedules through the existing Operator handler.
-- Its table constraint evaluates this pure validation function.
GRANT EXECUTE ON FUNCTION merchants.valid_weekly_hours(jsonb) TO scope_runtime;

CREATE OR REPLACE VIEW merchants.owner_availability AS
    SELECT l.provider_subject, a.store_id, a.accepting_orders, a.pause_reason, a.revision,
           a.pickup_enabled, a.delivery_enabled, a.schedule_enabled,
           CASE WHEN a.schedule_enabled THEN merchants.store_schedule_open(a.store_id, now()) ELSE true END AS open_now,
           'Asia/Aden'::text AS time_zone, a.weekly_hours,
           COALESCE((SELECT jsonb_agg(to_char(c.local_date, 'YYYY-MM-DD') ORDER BY c.local_date)
                     FROM merchants.store_schedule_closures c WHERE c.store_id = a.store_id), '[]'::jsonb) AS closed_dates,
           COALESCE((SELECT jsonb_agg(jsonb_build_object('cityId',c.id,'countryCode',c.country_code,
                       'cityName',c.name,'serviceAreaId',sa.id,'serviceAreaName',sa.name)
                       ORDER BY c.country_code,lower(c.name),c.id,lower(sa.name),sa.id)
               FROM merchants.store_service_areas ssa
               JOIN geography.service_areas sa ON sa.id=ssa.service_area_id AND sa.active
               JOIN geography.cities c ON c.id=sa.city_id AND c.active
               WHERE ssa.store_id=a.store_id),'[]'::jsonb) AS service_areas,
           a.store_delivery_enabled, a.platform_delivery_enabled,
           a.platform_city_id, a.outside_platform_hours_policy
    FROM merchants.store_availability a
    JOIN merchants.store_owners o ON o.store_id=a.store_id
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=a.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_availability_with_city(
    subject uuid,target bigint,expected bigint,accepting boolean,reason text,pickup boolean,delivery boolean,
    schedule_enabled boolean,weekly_hours jsonb,closed_dates jsonb,service_area_ids bigint[],
    store_delivery_enabled boolean,platform_delivery_enabled boolean,city bigint,policy text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result bigint;
BEGIN
    IF policy IS NOT NULL AND policy NOT IN ('delivery_only','all_orders') THEN RETURN -3; END IF;
    IF city IS NOT NULL THEN
        PERFORM 1 FROM geography.cities WHERE id=city AND active FOR SHARE;
        IF NOT FOUND THEN RETURN -3; END IF;
    END IF;
    result:=merchants.set_store_availability(subject,target,expected,accepting,reason,pickup,delivery,
        schedule_enabled,weekly_hours,closed_dates,service_area_ids,store_delivery_enabled,platform_delivery_enabled);
    IF result>0 THEN
        UPDATE merchants.store_availability
        SET platform_city_id=coalesce(city,platform_city_id),
            outside_platform_hours_policy=coalesce(policy,outside_platform_hours_policy)
        WHERE store_id=target;
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_store_availability_with_city(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb,bigint[],boolean,boolean,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.set_store_availability_with_city(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb,bigint[],boolean,boolean,bigint,text) TO scope_runtime;

-- All new order paths converge on this table. Existing request replays return
-- before insertion, so later schedule changes cannot invalidate a receipt.
-- +goose StatementBegin
CREATE FUNCTION commerce.enforce_store_city_hours() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE city bigint;
BEGIN
    SELECT platform_city_id INTO city FROM merchants.store_availability
    WHERE store_id=NEW.store_id FOR SHARE;
    IF city IS NULL THEN
        -- Until schedules are enabled, existing stores retain their open behavior.
        IF EXISTS(SELECT FROM geography.city_operating_hours WHERE schedule_enabled) THEN
            RAISE EXCEPTION 'Store platform city must be selected' USING ERRCODE='40001';
        END IF;
        RETURN NEW;
    END IF;
    PERFORM 1 FROM geography.cities WHERE id=city AND active FOR SHARE;
    IF NOT FOUND OR NOT geography.store_allowed_for_city_hours(NEW.store_id,city,NEW.handover_method,now()) THEN
        RAISE EXCEPTION 'Store is outside platform operating hours' USING ERRCODE='40001';
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.enforce_store_city_hours() FROM PUBLIC,scope_runtime;
CREATE TRIGGER enforce_store_city_hours BEFORE INSERT ON commerce.orders
FOR EACH ROW EXECUTE FUNCTION commerce.enforce_store_city_hours();

-- +goose Down
REVOKE EXECUTE ON FUNCTION merchants.valid_weekly_hours(jsonb) FROM scope_runtime;
DROP TRIGGER enforce_store_city_hours ON commerce.orders;
DROP FUNCTION commerce.enforce_store_city_hours();
DROP FUNCTION merchants.set_store_availability_with_city(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb,bigint[],boolean,boolean,bigint,text);
DROP VIEW merchants.owner_availability;
CREATE OR REPLACE VIEW merchants.owner_availability AS
    SELECT l.provider_subject, a.store_id, a.accepting_orders, a.pause_reason, a.revision,
           a.pickup_enabled, a.delivery_enabled, a.schedule_enabled,
           CASE WHEN a.schedule_enabled THEN merchants.store_schedule_open(a.store_id, now()) ELSE true END AS open_now,
           'Asia/Aden'::text AS time_zone, a.weekly_hours,
           COALESCE((SELECT jsonb_agg(to_char(c.local_date, 'YYYY-MM-DD') ORDER BY c.local_date)
                     FROM merchants.store_schedule_closures c WHERE c.store_id = a.store_id), '[]'::jsonb) AS closed_dates,
           COALESCE((
               SELECT jsonb_agg(
                   jsonb_build_object(
                       'cityId', c.id,
                       'countryCode', c.country_code,
                       'cityName', c.name,
                       'serviceAreaId', sa.id,
                       'serviceAreaName', sa.name
                   )
                   ORDER BY c.country_code, lower(c.name), c.id, lower(sa.name), sa.id
               )
               FROM merchants.store_service_areas ssa
               JOIN geography.service_areas sa ON sa.id = ssa.service_area_id AND sa.active
               JOIN geography.cities c ON c.id = sa.city_id AND c.active
               WHERE ssa.store_id = a.store_id
           ), '[]'::jsonb) AS service_areas,
           a.store_delivery_enabled,
           a.platform_delivery_enabled
    FROM merchants.store_availability a
    JOIN merchants.store_owners o ON o.store_id = a.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = a.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;
GRANT SELECT ON merchants.owner_availability TO scope_runtime;
ALTER TABLE merchants.store_availability DROP CONSTRAINT store_platform_city_safe_id, DROP COLUMN platform_city_id;
