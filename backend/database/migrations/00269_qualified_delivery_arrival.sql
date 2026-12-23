-- +goose Up
CREATE TABLE fulfillment.delivery_arrivals (
 order_id bigint PRIMARY KEY REFERENCES fulfillment.deliveries(order_id),
 captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
 arrived_at timestamptz NOT NULL,
 alert_mode text NOT NULL CHECK (alert_mode IN ('sound','vibrate','silent')),
 reminder_mode text NOT NULL CHECK (reminder_mode IN ('sound','vibrate','silent')),
 acknowledged_at timestamptz,
 resolved_at timestamptz,
 contact_case_id bigint REFERENCES support.cases(id),
 resolved_by bigint REFERENCES identity.people(id),
 resolution text,
 CHECK ((resolved_at IS NULL AND resolved_by IS NULL AND resolution IS NULL) OR
        (resolved_at IS NOT NULL AND resolved_by IS NOT NULL AND resolution IS NOT NULL
         AND char_length(resolution) BETWEEN 1 AND 1000 AND resolution=btrim(resolution)
         AND resolution !~ '[[:cntrl:]]')),
 CHECK (acknowledged_at IS NULL OR acknowledged_at>=arrived_at),
 CHECK (resolved_at IS NULL OR resolved_at>=arrived_at+interval '5 minutes')
);
REVOKE ALL ON fulfillment.delivery_arrivals FROM PUBLIC,scope_runtime;
CREATE TABLE fulfillment.arrival_challenges (
 order_id bigint PRIMARY KEY REFERENCES fulfillment.deliveries(order_id),
 captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
 challenge_id uuid NOT NULL,
 expires_at timestamptz NOT NULL
);
REVOKE ALL ON fulfillment.arrival_challenges FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION notifications.delivery_arrival_mode(target bigint, moment timestamptz)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce((
  SELECT CASE WHEN b.quiet_start IS NOT NULL AND
    CASE WHEN b.quiet_start<b.quiet_end THEN m.minute>=b.quiet_start AND m.minute<b.quiet_end
         ELSE m.minute>=b.quiet_start OR m.minute<b.quiet_end END
    THEN 'silent' ELSE coalesce(b.mode,'sound') END
  FROM commerce.order_saved_addresses s
  JOIN commerce.orders o ON o.id=s.order_id
  JOIN geography.customer_addresses a ON a.id=s.address_id AND a.person_id=o.customer_person_id
    AND a.service_area_id=o.delivery_service_area_id AND a.address=o.delivery_address
  LEFT JOIN notifications.address_arrival_bells b ON b.address_id=a.id
  CROSS JOIN LATERAL (SELECT extract(hour FROM moment AT TIME ZONE 'Asia/Aden')::integer*60+
    extract(minute FROM moment AT TIME ZONE 'Asia/Aden')::integer AS minute) m
  WHERE s.order_id=target
 ),CASE WHEN EXISTS(SELECT FROM commerce.order_saved_addresses WHERE order_id=target) THEN 'silent' ELSE 'sound' END);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.delivery_arrival_mode(bigint,timestamptz) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION fulfillment.arrival_json(a fulfillment.delivery_arrivals, viewer text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION fulfillment.arrival_json(fulfillment.delivery_arrivals,text) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION fulfillment.begin_arrival(subject uuid,target bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_arrival(subject uuid,target bigint,challenge uuid,lat double precision,lon double precision)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION fulfillment.read_arrival(subject uuid,target bigint,actor text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION fulfillment.acknowledge_arrival(subject uuid,target bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION support.contact_delivery_arrival(subject uuid,target bigint,key uuid,message text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; customer bigint; a fulfillment.delivery_arrivals; c support.cases; prior text;
BEGIN
 person:=support.actor(subject,true);
 IF person IS NULL THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid OR message IS NULL
  OR char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 SELECT customer_person_id INTO customer FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target AND stage='picked_up') THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO a FROM fulfillment.delivery_arrivals WHERE order_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF a.contact_case_id IS NOT NULL THEN
  SELECT body INTO prior FROM support.messages WHERE case_id=a.contact_case_id AND actor_id=person AND role='operator' AND request_id=key;
  IF prior IS DISTINCT FROM message THEN RETURN '409'::jsonb; END IF;
  RETURN fulfillment.arrival_json(a,'operator');
 END IF;
 IF a.acknowledged_at IS NOT NULL OR a.resolved_at IS NOT NULL OR clock_timestamp()<a.arrived_at+interval '5 minutes'
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO support.cases(order_id,customer_id,request_id,subject)
 VALUES(target,customer,key,'متابعة وصول التوصيل') ON CONFLICT(customer_id,request_id) DO NOTHING RETURNING * INTO c;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 INSERT INTO support.messages(case_id,actor_id,role,request_id,body) VALUES(c.id,person,'operator',key,message);
 UPDATE fulfillment.delivery_arrivals SET contact_case_id=c.id WHERE order_id=target RETURNING * INTO a;
 RETURN fulfillment.arrival_json(a,'operator');
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION fulfillment.resolve_arrival(subject uuid,target bigint,explanation text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION fulfillment.arrival_queue(subject uuid,before_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION fulfillment.begin_arrival(uuid,bigint),fulfillment.record_arrival(uuid,bigint,uuid,double precision,double precision),
 support.contact_delivery_arrival(uuid,bigint,uuid,text),
 fulfillment.read_arrival(uuid,bigint,text),fulfillment.acknowledge_arrival(uuid,bigint),
 fulfillment.resolve_arrival(uuid,bigint,text),fulfillment.arrival_queue(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.begin_arrival(uuid,bigint),fulfillment.record_arrival(uuid,bigint,uuid,double precision,double precision),
 support.contact_delivery_arrival(uuid,bigint,uuid,text),
 fulfillment.read_arrival(uuid,bigint,text),fulfillment.acknowledge_arrival(uuid,bigint),
 fulfillment.resolve_arrival(uuid,bigint,text),fulfillment.arrival_queue(uuid,bigint) TO scope_runtime;
-- +goose Down
-- Forward recovery preserves arrival and resolution evidence.
