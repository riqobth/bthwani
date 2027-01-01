-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION content.operator_list_service_reels(subject uuid, p_service text, p_status text, p_limit integer, p_before bigint) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 PERFORM 1 FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,o;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 IF p_service IS NULL OR p_service NOT IN ('shopping','reservations') OR
    p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR
    (p_before IS NOT NULL AND p_before<1) OR
    (p_status IS NOT NULL AND p_status NOT IN ('draft','pending_review','published','rejected','taken_down'))
 THEN RETURN '400'::jsonb; END IF;
 RETURN coalesce((
  SELECT jsonb_agg(content.discovery_reel_json(r,true) ORDER BY r.id DESC)
  FROM (
   SELECT * FROM content.discovery_reels
   WHERE (p_status IS NULL OR status=p_status) AND (p_before IS NULL OR id<p_before)
    AND ((p_service='shopping' AND target_type IN ('store','product','offer')) OR
         (p_service='reservations' AND target_type='reservation_offer'))
   ORDER BY id DESC LIMIT p_limit
  ) r
 ),'[]'::jsonb);
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_list_service_reels(subject uuid, p_service text, p_status text, p_limit integer, p_before bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_list_service_reels(subject uuid, p_service text, p_status text, p_limit integer, p_before bigint) TO scope_runtime;

-- +goose Down
DROP FUNCTION content.operator_list_service_reels(uuid,text,text,integer,bigint);
