-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION shopping.accept_quote(subject uuid, target_request_id bigint, expected_revision bigint, target_quote_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    customer_id bigint;
    req shopping.requests;
    quote shopping.quotes;
BEGIN
    SELECT person_id INTO customer_id FROM identity.identity_links WHERE provider_subject=subject;
    IF customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501';
    END IF;
    SELECT * INTO req FROM shopping.requests
    WHERE id=target_request_id AND customer_person_id=customer_id FOR UPDATE;
    IF NOT FOUND OR req.revision IS DISTINCT FROM expected_revision OR req.state <> 'quoted' THEN
        RAISE EXCEPTION 'Quote missing or revision conflict' USING ERRCODE='PT409';
    END IF;
    SELECT * INTO quote FROM shopping.quotes WHERE request_id=target_request_id
    ORDER BY revision DESC LIMIT 1;
    IF NOT FOUND OR quote.revision IS DISTINCT FROM target_quote_revision OR quote.expires_at <= clock_timestamp()
       OR quote.destination_request_id IS DISTINCT FROM req.id OR quote.estimated_delivery_at IS NULL OR quote.estimated_delivery_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'Quote missing, replaced or expired' USING ERRCODE='PT409';
    END IF;
    PERFORM shopping.require_active_destination(req.id);
    UPDATE shopping.quotes SET accepted_at=clock_timestamp() WHERE id=quote.id;
    UPDATE shopping.requests SET state='accepted',accepted_quote_revision=quote.revision,
      revision=revision+1,updated_at=clock_timestamp() WHERE id=target_request_id RETURNING revision INTO req.revision;
    RETURN req.revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.accept_quote(subject uuid, target_request_id bigint, expected_revision bigint, target_quote_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.accept_quote(subject uuid, target_request_id bigint, expected_revision bigint, target_quote_revision bigint) TO scope_runtime;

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
CREATE FUNCTION shopping.cancel_request(subject uuid, request_id bigint, expected_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    customer_id bigint;
    next_rev bigint;
BEGIN
    SELECT l.person_id INTO customer_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;
    IF customer_id IS NULL THEN
        RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501';
    END IF;
    UPDATE shopping.requests
    SET state = 'cancelled',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = request_id
      AND customer_person_id = customer_id
      AND revision = expected_revision
      AND state IN ('draft', 'quoted', 'accepted')
    RETURNING revision INTO next_rev;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Shopping request cannot be cancelled' USING ERRCODE='PT409';
    END IF;
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.cancel_request(subject uuid, request_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.cancel_request(subject uuid, request_id bigint, expected_revision bigint) TO scope_runtime;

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
CREATE FUNCTION shopping.confirm_legacy_delivery(subject uuid, key uuid, target bigint, expected bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; args jsonb; prior jsonb; result jsonb; req shopping.requests; legacy fulfillment.shopping_legacy_custody;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Customer access denied' USING ERRCODE='42501'; END IF;
 IF target IS NULL OR target<1 OR expected IS NULL OR expected<1 THEN
  RAISE EXCEPTION 'Invalid legacy confirmation' USING ERRCODE='22023'; END IF;
 args:=jsonb_build_array(target,expected);
 prior:=fulfillment.shopping_group_replay(actor,key,'confirm_legacy',args);
 IF prior IS NOT NULL THEN RETURN prior; END IF;
 SELECT * INTO req FROM shopping.requests WHERE id=target AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO legacy FROM fulfillment.shopping_legacy_custody WHERE request_id=target FOR UPDATE;
 IF NOT FOUND OR legacy.old_state<>'delivered' OR legacy.resolved_at IS NOT NULL
  OR req.state<>'delivery_unverified' OR req.revision<>expected THEN
  RAISE EXCEPTION 'Legacy delivery changed' USING ERRCODE='40001'; END IF;
 UPDATE fulfillment.shopping_legacy_custody SET resolved_by=actor,resolution_note='Customer confirmed receipt',
  resolution_kind='customer',resolved_at=clock_timestamp() WHERE request_id=target;
 UPDATE shopping.requests SET state='legacy_delivery_confirmed',revision=revision+1,updated_at=clock_timestamp() WHERE id=target;
 result:=jsonb_build_object('id',target,'revision',expected+1);
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,'confirm_legacy',args,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.confirm_legacy_delivery(subject uuid, key uuid, target bigint, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.confirm_legacy_delivery(subject uuid, key uuid, target bigint, expected bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.create_request_with_destination(subject uuid, target_key uuid, target_url text, target_options text, target_quantity bigint, selection jsonb) RETURNS TABLE(id bigint, state text, revision bigint)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; req shopping.requests; previous jsonb;
BEGIN
    IF target_key IS NULL OR target_key='00000000-0000-0000-0000-000000000000'::uuid THEN
      RAISE EXCEPTION 'Request key required' USING ERRCODE='22023';
    END IF;
    SELECT p.id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
      WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RAISE EXCEPTION 'Customer identity required' USING ERRCODE='42501'; END IF;
    INSERT INTO shopping.requests(customer_person_id,creation_key,product_url,options_text,quantity)
      VALUES(person,target_key,target_url,coalesce(target_options,''),target_quantity)
      ON CONFLICT ON CONSTRAINT shopping_request_creation_key DO NOTHING RETURNING * INTO req;
    IF FOUND THEN
      PERFORM shopping.capture_destination(subject,req.id,selection,NULL);
    ELSE
      SELECT * INTO STRICT req FROM shopping.requests r WHERE r.customer_person_id=person AND r.creation_key=target_key;
      SELECT d.selection INTO previous FROM shopping.delivery_destinations d WHERE d.request_id=req.id AND d.attached_from_revision IS NULL;
      IF req.product_url IS DISTINCT FROM target_url OR req.options_text IS DISTINCT FROM coalesce(target_options,'')
        OR req.quantity IS DISTINCT FROM target_quantity OR previous IS DISTINCT FROM selection THEN
        RAISE EXCEPTION 'Request key has different input' USING ERRCODE='PT409';
      END IF;
    END IF;
    RETURN QUERY SELECT req.id,req.state,req.revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.create_request_with_destination(subject uuid, target_key uuid, target_url text, target_options text, target_quantity bigint, selection jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION shopping.issue_quote(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor_id bigint; next_rev bigint;
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    IF expires_at IS NULL OR expires_at<=clock_timestamp() THEN
        RAISE EXCEPTION 'Quote expiry must be in the future' USING ERRCODE='22023';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    UPDATE shopping.requests r SET state='quoted',accepted_quote_revision=NULL,
      revision=r.revision+1,updated_at=clock_timestamp()
    WHERE r.id=target_request_id AND r.revision=expected_revision AND r.state IN ('draft','quoted','accepted')
      AND NOT EXISTS (SELECT FROM shopping.purchase_attempts a WHERE a.request_id=r.id AND a.status IN ('pending','unknown'))
    RETURNING r.revision INTO next_rev;
    IF NOT FOUND THEN RAISE EXCEPTION 'Shopping request cannot be quoted' USING ERRCODE='PT409'; END IF;
    INSERT INTO shopping.quotes(request_id,revision,currency,product_minor,international_ship_minor,duties_fees_minor,
      local_delivery_minor,expires_at,created_by)
    VALUES(target_request_id,quote_revision,curr,product_minor,international_ship_minor,duties_fees_minor,
      local_delivery_minor,expires_at,actor_id);
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.issue_quote(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION shopping.issue_quote_with_estimate(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone, estimated_delivery_at timestamp with time zone) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    next_revision bigint;
    current_quote_revision bigint;
BEGIN
    IF NOT shopping.has_grant(subject,'sourcing_manage') THEN
        RAISE EXCEPTION 'Shopping sourcing access denied' USING ERRCODE='42501';
    END IF;
    -- Serialize the quote sequence with acceptance and other quote writers.
    PERFORM 1 FROM shopping.requests WHERE id=target_request_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Shopping request missing' USING ERRCODE='PT409';
    END IF;
    PERFORM shopping.require_active_destination(target_request_id);
    SELECT coalesce(max(q.revision),0) INTO current_quote_revision
    FROM shopping.quotes q WHERE q.request_id=target_request_id;
    IF quote_revision IS NULL OR quote_revision <> current_quote_revision+1 THEN
        RAISE EXCEPTION 'Quote revision must follow the current quote' USING ERRCODE='PT409';
    END IF;
    IF estimated_delivery_at IS NULL OR estimated_delivery_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'Future delivery estimate required' USING ERRCODE='22023';
    END IF;
    next_revision := shopping.issue_quote(subject,target_request_id,expected_revision,quote_revision,
      curr,product_minor,international_ship_minor,duties_fees_minor,local_delivery_minor,expires_at);
    UPDATE shopping.quotes q SET estimated_delivery_at=issue_quote_with_estimate.estimated_delivery_at,destination_request_id=target_request_id
    WHERE q.request_id=target_request_id AND q.revision=quote_revision;
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.issue_quote_with_estimate(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone, estimated_delivery_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.issue_quote_with_estimate(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone, estimated_delivery_at timestamp with time zone) TO scope_runtime;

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
