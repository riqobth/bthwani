-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.acknowledge_arrival(subject uuid, target bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; a fulfillment.delivery_arrivals;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 PERFORM 1 FROM commerce.orders WHERE id=target AND customer_person_id=person AND status='ready' FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target AND stage='picked_up') THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO a FROM fulfillment.delivery_arrivals WHERE order_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF a.resolved_at IS NOT NULL THEN RETURN '409'::jsonb; END IF;
 IF a.acknowledged_at IS NULL THEN
  UPDATE fulfillment.delivery_arrivals SET acknowledged_at=clock_timestamp() WHERE order_id=target RETURNING * INTO a;
 END IF;
 RETURN fulfillment.arrival_json(a,'customer');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.acknowledge_arrival(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.acknowledge_arrival(subject uuid, target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.arrival_json(a fulfillment.delivery_arrivals, viewer text) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('orderId',a.order_id,'arrivedAt',a.arrived_at,
   'reminderAt',a.arrived_at+interval '2 minutes','deadlineAt',a.arrived_at+interval '5 minutes',
   'serverNow',greatest(statement_timestamp(),a.arrived_at),'acknowledgedAt',a.acknowledged_at,'resolvedAt',a.resolved_at,
   'alertMode',CASE WHEN viewer='customer' THEN a.alert_mode ELSE 'silent' END,
   'reminderMode',CASE WHEN viewer='customer' THEN a.reminder_mode ELSE 'silent' END,
   'escalationDue',a.acknowledged_at IS NULL AND a.resolved_at IS NULL AND
      statement_timestamp()>=a.arrived_at+interval '5 minutes',
   'resolution',CASE WHEN viewer='operator' THEN a.resolution END,
   'contactCaseId',CASE WHEN viewer='operator' THEN a.contact_case_id END);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.arrival_json(a fulfillment.delivery_arrivals, viewer text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.arrival_queue(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id
  WHERE l.provider_subject=subject AND op.state='active') THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT a.* FROM fulfillment.delivery_arrivals a JOIN commerce.orders o ON o.id=a.order_id
  JOIN fulfillment.deliveries d ON d.order_id=a.order_id
  WHERE o.status='ready' AND d.stage='picked_up' AND a.acknowledged_at IS NULL AND a.resolved_at IS NULL
   AND a.arrived_at+interval '5 minutes'<=statement_timestamp() AND (before_id IS NULL OR a.order_id<before_id)
  ORDER BY a.order_id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(fulfillment.arrival_json(p::fulfillment.delivery_arrivals,'operator') ORDER BY p.order_id DESC)
  FROM (SELECT * FROM page ORDER BY order_id DESC LIMIT 50) p),'[]'::jsonb),
  'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.arrival_queue(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.arrival_queue(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.begin_arrival(subject uuid, target bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; key uuid:=gen_random_uuid(); expiry timestamptz:=clock_timestamp()+interval '30 seconds';
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF person IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target AND captain_id=person AND stage='picked_up')
 THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM fulfillment.captains WHERE person_id=person AND active FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM commerce.orders WHERE id=target AND delivery_latitude IS NOT NULL AND delivery_longitude IS NOT NULL)
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO fulfillment.arrival_challenges(order_id,captain_id,challenge_id,expires_at) VALUES(target,person,key,expiry)
 ON CONFLICT(order_id) DO UPDATE SET captain_id=excluded.captain_id,challenge_id=excluded.challenge_id,expires_at=excluded.expires_at;
 RETURN jsonb_build_object('challengeId',key,'expiresAt',expiry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.begin_arrival(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.begin_arrival(subject uuid, target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.read_arrival(subject uuid, target bigint, actor text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; a fulfillment.delivery_arrivals;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF person IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT ar.* INTO a FROM fulfillment.delivery_arrivals ar
 JOIN commerce.orders o ON o.id=ar.order_id JOIN fulfillment.deliveries d ON d.order_id=o.id
 WHERE ar.order_id=target AND o.status='ready' AND d.stage='picked_up' AND
  ((actor='customer' AND o.customer_person_id=person) OR
   (actor='captain' AND d.captain_id=person AND EXISTS(SELECT FROM fulfillment.captains c WHERE c.person_id=person AND c.active)) OR
   (actor='operator' AND EXISTS(SELECT FROM operators.operators op WHERE op.person_id=person AND op.state='active')));
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN fulfillment.arrival_json(a,actor);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.read_arrival(subject uuid, target bigint, actor text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.read_arrival(subject uuid, target bigint, actor text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_arrival(subject uuid, target bigint, challenge uuid, lat double precision, lon double precision) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; dest_lat double precision; dest_lon double precision;
 distance double precision; moment timestamptz; a fulfillment.delivery_arrivals;
BEGIN
 IF lat IS NULL OR lon IS NULL OR NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180) THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF person IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT o.delivery_latitude,o.delivery_longitude INTO dest_lat,dest_lon FROM commerce.orders o
  WHERE o.id=target AND o.status='ready' FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM fulfillment.deliveries d WHERE d.order_id=target AND d.captain_id=person AND d.stage='picked_up')
 THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM fulfillment.captains WHERE person_id=person AND active FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO a FROM fulfillment.delivery_arrivals WHERE order_id=target;
 IF FOUND THEN RETURN fulfillment.arrival_json(a,'captain'); END IF;
 IF dest_lat IS NULL OR dest_lon IS NULL THEN RETURN '409'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM fulfillment.arrival_challenges c WHERE c.order_id=target AND c.captain_id=person
  AND c.challenge_id=challenge AND c.expires_at>clock_timestamp()) THEN RETURN '409'::jsonb; END IF;
 -- Haversine distance in metres. Coordinates are used transiently.
 distance:=6371000*2*asin(sqrt(least(1.0,greatest(0.0,
   power(sin(radians(dest_lat-lat)/2),2)+cos(radians(lat))*cos(radians(dest_lat))*
   power(sin(radians(dest_lon-lon)/2),2)))));
 IF distance>150 THEN RETURN '409'::jsonb; END IF;
 moment:=clock_timestamp();
 INSERT INTO fulfillment.delivery_arrivals(order_id,captain_id,arrived_at,alert_mode,reminder_mode)
 VALUES(target,person,moment,notifications.delivery_arrival_mode(target,moment),
  notifications.delivery_arrival_mode(target,moment+interval '2 minutes')) RETURNING * INTO a;
 DELETE FROM fulfillment.arrival_challenges WHERE order_id=target;
 RETURN fulfillment.arrival_json(a,'captain');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.record_arrival(subject uuid, target bigint, challenge uuid, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.record_arrival(subject uuid, target bigint, challenge uuid, lat double precision, lon double precision) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.resolve_arrival(subject uuid, target bigint, explanation text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; a fulfillment.delivery_arrivals;
BEGIN
 IF explanation IS NULL OR char_length(explanation) NOT BETWEEN 1 AND 1000 OR explanation<>btrim(explanation)
  OR explanation ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id
 WHERE l.provider_subject=subject AND op.state='active' FOR SHARE OF l,op;
 IF person IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target AND stage='picked_up') THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO a FROM fulfillment.delivery_arrivals WHERE order_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF a.resolved_at IS NOT NULL THEN
  IF a.resolved_by<>person OR a.resolution<>explanation THEN RETURN '409'::jsonb; END IF;
  RETURN fulfillment.arrival_json(a,'operator');
 END IF;
 IF a.acknowledged_at IS NOT NULL OR a.contact_case_id IS NULL OR clock_timestamp()<a.arrived_at+interval '5 minutes' THEN RETURN '409'::jsonb; END IF;
 UPDATE fulfillment.delivery_arrivals SET resolved_at=clock_timestamp(),resolved_by=person,resolution=explanation
 WHERE order_id=target RETURNING * INTO a;
 RETURN fulfillment.arrival_json(a,'operator');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.resolve_arrival(subject uuid, target bigint, explanation text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.resolve_arrival(subject uuid, target bigint, explanation text) TO scope_runtime;
