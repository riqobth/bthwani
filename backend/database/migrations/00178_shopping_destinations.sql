-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION shopping.attach_destination(subject uuid, target bigint, expected_revision bigint, selection jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; req shopping.requests; previous shopping.delivery_destinations;
BEGIN
    SELECT p.id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
      WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501'; END IF;
    SELECT * INTO req FROM shopping.requests WHERE id=target AND customer_person_id=person FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
    SELECT * INTO previous FROM shopping.delivery_destinations WHERE request_id=target;
    IF FOUND THEN
      IF previous.attached_from_revision=expected_revision AND previous.selection=selection THEN
        RETURN expected_revision+1;
      END IF;
      RAISE EXCEPTION 'Destination already bound' USING ERRCODE='PT409';
    END IF;
    IF req.revision IS DISTINCT FROM expected_revision OR req.state NOT IN ('draft','quoted','accepted')
      OR EXISTS (SELECT FROM shopping.purchase_attempts a WHERE a.request_id=target AND a.status IN ('pending','unknown','confirmed')) THEN
      RAISE EXCEPTION 'Destination cannot be attached' USING ERRCODE='PT409';
    END IF;
    PERFORM shopping.capture_destination(subject,target,selection,expected_revision);
    UPDATE shopping.requests SET state='draft',accepted_quote_revision=NULL,revision=revision+1,updated_at=clock_timestamp()
      WHERE id=target;
    RETURN expected_revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.attach_destination(subject uuid, target bigint, expected_revision bigint, selection jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.attach_destination(subject uuid, target bigint, expected_revision bigint, selection jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.capture_destination(subject uuid, target bigint, selection jsonb, from_revision bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    person bigint;
    addr geography.customer_addresses;
    area geography.service_areas;
    city geography.cities;
    address_id bigint;
    address_revision bigint;
    area_id bigint;
    street text;
    recipient text;
    lat double precision;
    lon double precision;
BEGIN
    SELECT p.id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
      WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501'; END IF;
    PERFORM 1 FROM shopping.requests WHERE id=target AND customer_person_id=person FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409'; END IF;
    IF selection IS NULL OR jsonb_typeof(selection)<>'object' THEN
      RAISE EXCEPTION 'Destination required' USING ERRCODE='22023';
    END IF;
    IF selection->>'kind'='saved' THEN
      IF selection-ARRAY['kind','addressId','addressRevision'] <> '{}'::jsonb
         OR jsonb_typeof(selection->'addressId') IS DISTINCT FROM 'number'
         OR jsonb_typeof(selection->'addressRevision') IS DISTINCT FROM 'string'
         OR coalesce(selection->>'addressId','') !~ '^[1-9][0-9]{0,15}$'
         OR coalesce(selection->>'addressRevision','') !~ '^[1-9][0-9]{0,18}$' THEN
        RAISE EXCEPTION 'Invalid saved address selection' USING ERRCODE='22023';
      END IF;
      IF (selection->>'addressId')::numeric>9007199254740991 OR
         (selection->>'addressRevision')::numeric>9223372036854775807 THEN
        RAISE EXCEPTION 'Invalid saved address selection' USING ERRCODE='22023';
      END IF;
      address_id:=(selection->>'addressId')::bigint;
      address_revision:=(selection->>'addressRevision')::bigint;
      SELECT * INTO addr FROM geography.customer_addresses
        WHERE id=address_id AND person_id=person FOR SHARE;
      IF NOT FOUND OR addr.revision<>address_revision THEN
        RAISE EXCEPTION 'Saved address unavailable or changed' USING ERRCODE='PT409';
      END IF;
      area_id:=addr.service_area_id; street:=addr.address; recipient:=addr.recipient_name;
      lat:=addr.latitude; lon:=addr.longitude;
    ELSIF selection->>'kind'='manual' THEN
      IF selection-ARRAY['kind','serviceAreaId','address','recipientName','latitude','longitude'] <> '{}'::jsonb
         OR jsonb_typeof(selection->'serviceAreaId') IS DISTINCT FROM 'number'
         OR jsonb_typeof(selection->'address') IS DISTINCT FROM 'string'
         OR jsonb_typeof(selection->'recipientName') IS DISTINCT FROM 'string'
         OR coalesce(selection->>'serviceAreaId','') !~ '^[1-9][0-9]{0,15}$' THEN
        RAISE EXCEPTION 'Invalid delivery destination' USING ERRCODE='22023';
      END IF;
      IF (selection->>'serviceAreaId')::numeric>9007199254740991 THEN
        RAISE EXCEPTION 'Invalid service area' USING ERRCODE='22023';
      END IF;
      area_id:=(selection->>'serviceAreaId')::bigint;
      street:=selection->>'address'; recipient:=selection->>'recipientName';
      IF (selection ? 'latitude')<>(selection ? 'longitude') THEN
        RAISE EXCEPTION 'Coordinate pair required' USING ERRCODE='22023';
      END IF;
      IF selection ? 'latitude' THEN
        IF jsonb_typeof(selection->'latitude') IS DISTINCT FROM 'number'
           OR jsonb_typeof(selection->'longitude') IS DISTINCT FROM 'number'
           OR (selection->>'latitude')::numeric NOT BETWEEN -90 AND 90
           OR (selection->>'longitude')::numeric NOT BETWEEN -180 AND 180 THEN
          RAISE EXCEPTION 'Invalid coordinates' USING ERRCODE='22023';
        END IF;
        lat:=(selection->>'latitude')::double precision; lon:=(selection->>'longitude')::double precision;
      END IF;
    ELSE
      RAISE EXCEPTION 'Unknown destination selection' USING ERRCODE='22023';
    END IF;
    IF street IS NULL OR char_length(street) NOT BETWEEN 1 AND 240 OR btrim(street)<>street OR street ~ '[[:cntrl:]]'
       OR recipient IS NULL OR char_length(recipient) NOT BETWEEN 1 AND 100 OR btrim(recipient)<>recipient OR recipient ~ '[[:cntrl:]]' THEN
      RAISE EXCEPTION 'Invalid destination text' USING ERRCODE='22023';
    END IF;
    SELECT sa.* INTO area FROM geography.service_areas sa WHERE sa.id=area_id FOR SHARE;
    IF NOT FOUND OR NOT area.active THEN RAISE EXCEPTION 'Service area unavailable' USING ERRCODE='PT409'; END IF;
    SELECT * INTO city FROM geography.cities WHERE id=area.city_id FOR SHARE;
    IF NOT FOUND OR NOT city.active THEN RAISE EXCEPTION 'City unavailable' USING ERRCODE='PT409'; END IF;
    INSERT INTO shopping.delivery_destinations(request_id,selection,source_address_id,source_address_revision,
      service_area_id,service_area_name,city_id,city_name,address,recipient_name,latitude,longitude,attached_from_revision)
    VALUES(target,selection,address_id,address_revision,area.id,area.name,city.id,city.name,street,recipient,lat,lon,from_revision);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.capture_destination(subject uuid, target bigint, selection jsonb, from_revision bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION shopping.require_active_destination(target bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE target_area_id bigint; target_city_id bigint; is_active boolean;
BEGIN
    SELECT d.service_area_id,d.city_id INTO target_area_id,target_city_id FROM shopping.delivery_destinations d WHERE d.request_id=target;
    IF NOT FOUND THEN RAISE EXCEPTION 'Delivery destination required' USING ERRCODE='PT409'; END IF;
    SELECT sa.active AND c.active INTO is_active FROM geography.service_areas sa
      JOIN geography.cities c ON c.id=sa.city_id WHERE sa.id=target_area_id AND c.id=target_city_id FOR SHARE OF sa,c;
    IF NOT FOUND OR NOT is_active THEN RAISE EXCEPTION 'Delivery area unavailable' USING ERRCODE='PT409'; END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.require_active_destination(target bigint) FROM PUBLIC;
