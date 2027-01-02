-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION support.operator_service_queue(subject uuid, before_id bigint, filter_state text, service text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF support.actor(subject,true) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF service IS NULL OR service NOT IN ('shopping','rides') OR filter_state IS NULL OR
  filter_state NOT IN ('all','open','resolved','escalated') OR (before_id IS NOT NULL AND before_id<1)
 THEN RETURN '400'::jsonb; END IF;
 WITH activity AS (
  SELECT m.case_id,max(m.id) AS latest FROM support.messages m JOIN support.cases c ON c.id=m.case_id
  WHERE ((service='shopping' AND c.ride_id IS NULL) OR (service='rides' AND c.ride_id IS NOT NULL))
   AND (filter_state='all' OR c.state=filter_state OR
    (filter_state='escalated' AND c.state='open' AND EXISTS(SELECT FROM support.escalations e WHERE e.case_id=c.id)))
  GROUP BY m.case_id
 ), page AS MATERIALIZED (
  SELECT c AS item,a.latest FROM activity a JOIN support.cases c ON c.id=a.case_id
  WHERE before_id IS NULL OR a.latest<before_id ORDER BY a.latest DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.case_json(p.item) ORDER BY p.latest DESC)
 FROM (SELECT * FROM page ORDER BY latest DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.operator_service_queue(subject uuid, before_id bigint, filter_state text, service text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.operator_service_queue(subject uuid, before_id bigint, filter_state text, service text) TO scope_runtime;

-- +goose Down
DROP FUNCTION support.operator_service_queue(uuid,bigint,text,text);
