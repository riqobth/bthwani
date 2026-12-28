-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_pin(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE existing bigint; result bigint; person bigint; old_lat double precision; old_lon double precision;
BEGIN
 IF (lat IS NULL)<>(lon IS NULL) OR
    (lat IS NOT NULL AND (handover_method IS DISTINCT FROM 'delivery' OR NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180))) THEN RETURN -2; END IF;
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
 WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN -4; END IF;
 existing:=commerce.customer_order_request(subject,request_key);
 IF existing>0 THEN
  SELECT o.delivery_latitude,o.delivery_longitude INTO old_lat,old_lon FROM commerce.orders o WHERE o.id=existing;
  IF old_lat IS DISTINCT FROM lat OR old_lon IS DISTINCT FROM lon THEN RETURN -1; END IF;
 END IF;
 result:=commerce.create_order_with_tender(subject,target_store,request_key,item_ids,quantities,handover_method,
  service_area_id,delivery_address,recipient_name,requested_source,pickup_branch,pickup_revision,coupon_code,tender,risk_confirmed);
 IF result>0 AND existing=0 AND lat IS NOT NULL THEN
  UPDATE commerce.orders SET delivery_latitude=lat,delivery_longitude=lon WHERE id=result;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_pin(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_pin(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_saved_address(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE existing bigint; result bigint; person bigint; previous bigint;
BEGIN
 IF saved_address IS NOT NULL AND (saved_address NOT BETWEEN 1 AND 9007199254740991
   OR handover_method IS DISTINCT FROM 'delivery') THEN RETURN -2; END IF;
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
 WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN -4; END IF;
 existing:=commerce.customer_order_request(subject,request_key);
 IF existing>0 THEN
  SELECT s.address_id INTO previous FROM commerce.order_saved_addresses s WHERE s.order_id=existing;
  IF previous IS DISTINCT FROM saved_address THEN RETURN -1; END IF;
 ELSIF saved_address IS NOT NULL THEN
  PERFORM 1 FROM geography.customer_addresses a
   WHERE a.id=saved_address AND a.person_id=person AND a.service_area_id=create_order_with_saved_address.service_area_id
    AND a.address=delivery_address AND a.recipient_name=create_order_with_saved_address.recipient_name
    AND a.latitude IS NOT DISTINCT FROM lat AND a.longitude IS NOT DISTINCT FROM lon
   FOR SHARE;
  IF NOT FOUND THEN RETURN -1; END IF;
 END IF;
 result:=commerce.create_order_with_pin(subject,target_store,request_key,item_ids,quantities,handover_method,
  service_area_id,delivery_address,recipient_name,requested_source,pickup_branch,pickup_revision,coupon_code,
  tender,risk_confirmed,lat,lon);
 IF result>0 AND existing=0 AND saved_address IS NOT NULL THEN
  INSERT INTO commerce.order_saved_addresses(order_id,address_id) VALUES(result,saved_address);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_saved_address(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_saved_address(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint) TO scope_runtime;
