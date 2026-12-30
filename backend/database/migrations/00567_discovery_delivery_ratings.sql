-- +goose Up
CREATE TABLE discovery.delivery_ratings (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
 customer_id bigint NOT NULL REFERENCES identity.people(id),
 score integer NOT NULL CHECK(score BETWEEN 1 AND 5),
 revision bigint NOT NULL DEFAULT 1 CHECK(revision>0),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE discovery.delivery_rating_history (
 order_id bigint NOT NULL REFERENCES discovery.delivery_ratings(order_id),
 revision bigint NOT NULL CHECK(revision>0),
 score integer NOT NULL CHECK(score BETWEEN 1 AND 5),
 PRIMARY KEY(order_id,revision)
);

-- +goose StatementBegin
CREATE FUNCTION discovery.order_delivery_rating(subject uuid,target bigint,desired integer,expected bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; o commerce.orders%ROWTYPE; d fulfillment.deliveries%ROWTYPE;
 rating discovery.delivery_ratings%ROWTYPE; eligible boolean:=false;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM identity.people WHERE id=actor FOR KEY SHARE;
 SELECT * INTO o FROM commerce.orders WHERE id=target AND customer_person_id=actor FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF desired IS NOT NULL AND (desired NOT BETWEEN 1 AND 5 OR expected IS NOT NULL AND
  (expected<1 OR expected>=9223372036854775807)) OR desired IS NULL AND expected IS NOT NULL
 THEN RETURN '400'::jsonb; END IF;
 IF o.status='completed' AND o.handover_method='delivery' AND o.delivery_source IN ('bthwani','store') THEN
  SELECT * INTO d FROM fulfillment.deliveries WHERE order_id=target FOR SHARE;
  eligible:=FOUND AND d.stage='delivered' AND d.captain_id IS NOT NULL AND EXISTS(
   SELECT FROM fulfillment.events WHERE order_id=target AND action='receive');
 END IF;
 IF eligible IS NOT TRUE THEN
  IF desired IS NOT NULL THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('orderId',target,'eligible',false,'score',NULL,'revision',NULL);
 END IF;
 IF desired IS NOT NULL THEN
  IF expected IS NULL THEN
   INSERT INTO discovery.delivery_ratings(order_id,captain_id,customer_id,score)
    VALUES(target,d.captain_id,actor,desired) ON CONFLICT DO NOTHING;
  END IF;
  SELECT * INTO rating FROM discovery.delivery_ratings WHERE order_id=target FOR UPDATE;
  IF NOT FOUND OR rating.captain_id<>d.captain_id OR rating.customer_id<>actor THEN RETURN '409'::jsonb; END IF;
  IF expected IS NULL THEN
   IF rating.score<>desired THEN RETURN '409'::jsonb; END IF;
  ELSIF rating.revision=expected+1 AND rating.score=desired THEN NULL;
  ELSIF rating.revision<>expected THEN RETURN '409'::jsonb;
  ELSIF rating.score<>desired THEN
   INSERT INTO discovery.delivery_rating_history VALUES(target,rating.revision,rating.score);
   UPDATE discovery.delivery_ratings SET score=desired,revision=revision+1 WHERE order_id=target RETURNING * INTO rating;
  END IF;
 ELSE
  SELECT * INTO rating FROM discovery.delivery_ratings WHERE order_id=target;
  IF FOUND AND (rating.captain_id<>d.captain_id OR rating.customer_id<>actor) THEN RETURN '409'::jsonb; END IF;
 END IF;
 RETURN jsonb_build_object('orderId',target,'eligible',true,'score',rating.score,'revision',rating.revision::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.order_delivery_rating(subject uuid,target bigint,desired integer,expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.order_delivery_rating(subject uuid,target bigint,desired integer,expected bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION discovery.captain_delivery_rating(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE captain bigint; result jsonb;
BEGIN
 SELECT c.person_id INTO captain FROM identity.identity_links l JOIN fulfillment.captains c ON c.person_id=l.person_id
 WHERE l.provider_subject=subject AND c.active FOR SHARE OF l,c;
 IF captain IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('orderId',d.order_id,'score',r.score) INTO result FROM fulfillment.deliveries d
 JOIN commerce.orders o ON o.id=d.order_id AND o.status='completed' AND o.handover_method='delivery' AND o.delivery_source IN ('bthwani','store')
 LEFT JOIN discovery.delivery_ratings r ON r.order_id=d.order_id AND r.captain_id=captain
 WHERE d.order_id=target AND d.captain_id=captain AND d.stage='delivered'
  AND EXISTS(SELECT FROM fulfillment.events e WHERE e.order_id=d.order_id AND e.action='receive');
 RETURN coalesce(result,'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.captain_delivery_rating(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.captain_delivery_rating(subject uuid,target bigint) TO scope_runtime;
