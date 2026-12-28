-- +goose Up
-- An event actor is not necessarily the custodian or the party responsible for cost.
-- +goose StatementBegin
CREATE FUNCTION fulfillment.support_review_custody(target_order bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
 SELECT jsonb_build_object(
  'stage',(SELECT stage FROM fulfillment.deliveries WHERE order_id=target_order),
  'captainId',(SELECT captain_id FROM fulfillment.deliveries WHERE order_id=target_order),
  'events',coalesce((SELECT jsonb_agg(jsonb_build_object('revision',e.revision,'actorId',e.actor_id,
    'action',e.action,'recordedAt',e.recorded_at) ORDER BY e.revision DESC)
    FROM (SELECT * FROM fulfillment.events WHERE order_id=target_order ORDER BY revision DESC LIMIT 100) e),'[]'::jsonb),
  'eventsTruncated',(SELECT count(*)>100 FROM fulfillment.events WHERE order_id=target_order));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.support_review_custody(target_order bigint) FROM PUBLIC;
