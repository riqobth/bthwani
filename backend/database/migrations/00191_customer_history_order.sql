-- +goose Up
-- Preserve descending ID order in the aggregated page.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.customer_ride_history(subject uuid, before_id bigint, exact_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; active jsonb; items jsonb; more boolean;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF person IS NULL THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(mobility.ride_json(r) ORDER BY r.id DESC),'[]'::jsonb)
 INTO active FROM mobility.rides r WHERE r.customer_person_id=person AND r.status NOT IN ('completed','cancelled');
 SELECT coalesce(jsonb_agg(mobility.ride_json(item) ORDER BY id DESC) FILTER (WHERE n<=20),'[]'::jsonb),
  count(*)>20 INTO items,more FROM (
   SELECT r AS item,r.id,row_number() OVER (ORDER BY r.id DESC) n
   FROM mobility.rides r WHERE r.customer_person_id=person
    AND r.status IN ('completed','cancelled') AND (before_id IS NULL OR r.id<before_id)
    AND (exact_id IS NULL OR r.id=exact_id) ORDER BY r.id DESC LIMIT 21
  ) page;
 RETURN jsonb_build_object('active',active,'items',items,'more',more);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.customer_ride_history(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.customer_ride_history(uuid,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.customer_parcel_history(subject uuid, before_id bigint, exact_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; active jsonb; items jsonb; more boolean;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF person IS NULL THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(logistics.parcel_json(r) ORDER BY r.id DESC),'[]'::jsonb)
 INTO active FROM logistics.parcel_requests r WHERE r.customer_person_id=person AND r.status NOT IN ('delivered','cancelled');
 SELECT coalesce(jsonb_agg(logistics.parcel_json(item) ORDER BY id DESC) FILTER (WHERE n<=20),'[]'::jsonb),
  count(*)>20 INTO items,more FROM (
   SELECT r AS item,r.id,row_number() OVER (ORDER BY r.id DESC) n
   FROM logistics.parcel_requests r WHERE r.customer_person_id=person
    AND r.status IN ('delivered','cancelled') AND (before_id IS NULL OR r.id<before_id)
    AND (exact_id IS NULL OR r.id=exact_id) ORDER BY r.id DESC LIMIT 21
  ) page;
 RETURN jsonb_build_object('active',active,'items',items,'more',more);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.customer_parcel_history(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.customer_parcel_history(uuid,bigint,bigint) TO scope_runtime;

-- +goose Down
-- Preserve corrected read behavior during forward recovery.
SELECT 1;
