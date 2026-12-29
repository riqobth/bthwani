-- +goose Up
-- Public ordering availability includes platform suspension. Owner availability stays raw.
CREATE OR REPLACE VIEW merchants.published_stores AS
 SELECT s.id,
    s.name,
    d.city,
    d.address,
    COALESCE(sc.name_ar, ''::text) AS activity,
    a.accepting_orders AND coalesce(suspension.state <> 'suspended',true) AS accepting_orders,
    CASE WHEN suspension.state='suspended' THEN ''::text ELSE a.pause_reason END AS pause_reason,
    a.pickup_enabled,
    a.delivery_enabled,
    a.schedule_enabled,
    merchants.store_schedule_open(a.store_id, now()) AS open_now,
    'Asia/Aden'::text AS time_zone,
    a.weekly_hours,
    COALESCE(( SELECT jsonb_agg(jsonb_build_object('cityId', c.id, 'countryCode', c.country_code, 'cityName', c.name, 'serviceAreaId', sa.id, 'serviceAreaName', sa.name) ORDER BY c.country_code, (lower(c.name)), c.id, (lower(sa.name)), sa.id) AS jsonb_agg
           FROM ((merchants.store_service_areas ssa
             JOIN geography.service_areas sa ON (((sa.id = ssa.service_area_id) AND sa.active)))
             JOIN geography.cities c ON (((c.id = sa.city_id) AND c.active)))
          WHERE (ssa.store_id = s.id)), '[]'::jsonb) AS service_areas,
    a.store_delivery_enabled,
    a.platform_delivery_enabled,
    d.category_id
   FROM (((((merchants.store_drafts d
     JOIN merchants.stores s ON ((s.id = d.store_id)))
     JOIN merchants.store_owners o ON ((o.store_id = s.id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     JOIN merchants.store_availability a ON ((a.store_id = s.id)))
     LEFT JOIN merchants.discovery_categories sc ON ((sc.id = d.category_id)))
   LEFT JOIN LATERAL (
     SELECT x.state FROM merchants.store_suspension_decisions x
     WHERE x.store_id=s.id ORDER BY x.revision DESC LIMIT 1
   ) suspension ON true
  WHERE (d.stage = 'published'::text);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.next_store_opening(target bigint, instant timestamp with time zone) RETURNS timestamp with time zone
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE schedule jsonb; candidate timestamptz;
BEGIN
 SELECT a.weekly_hours INTO schedule
 FROM merchants.store_availability a JOIN merchants.published_stores s ON s.id=a.store_id
 WHERE a.store_id=target AND s.accepting_orders AND a.schedule_enabled;
 IF NOT FOUND OR instant IS NULL OR merchants.store_schedule_open(target,instant) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(schedule) d WHERE jsonb_array_length(d)>0) THEN RETURN NULL; END IF;
 -- At most 366 saved closure dates plus one weekly cycle. Midnight also
 -- covers an overnight period that resumes after a closure.
 FOR candidate IN
  WITH days AS (
   SELECT (instant AT TIME ZONE 'Asia/Aden')::date+n AS day FROM generate_series(0,373) n
  ), boundaries AS (
   SELECT day::timestamp AS local_time FROM days
   UNION ALL
   SELECT day::timestamp+(p->>'opensAt')::time FROM days
   CROSS JOIN LATERAL jsonb_array_elements(schedule->extract(dow FROM day)::integer) p
  )
  SELECT DISTINCT local_time AT TIME ZONE 'Asia/Aden' FROM boundaries
  WHERE local_time > instant AT TIME ZONE 'Asia/Aden'
  ORDER BY 1
 LOOP
  IF merchants.store_schedule_open(target,candidate) THEN RETURN candidate; END IF;
 END LOOP;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.next_store_opening(target bigint, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.next_store_opening(target bigint, instant timestamp with time zone) TO scope_runtime;
