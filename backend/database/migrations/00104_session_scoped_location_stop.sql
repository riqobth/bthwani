-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION fulfillment.clear_live_location_session(subject uuid,target bigint,session_key uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint;
BEGIN
    IF session_key IS NULL OR session_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN 400; END IF;
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN 404; END IF;
    -- Serialize with start, writes and delivery transitions.
    PERFORM 1 FROM commerce.orders WHERE id=target FOR UPDATE;
    DELETE FROM fulfillment.live_locations l USING fulfillment.location_sessions s
      WHERE l.order_id=target AND s.order_id=l.order_id AND l.captain_id=person
        AND s.captain_id=person AND s.session_id=session_key;
    DELETE FROM fulfillment.location_sessions
      WHERE order_id=target AND captain_id=person AND session_id=session_key;
    RETURN 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.clear_live_location_session(uuid,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.clear_live_location_session(uuid,bigint,uuid) TO scope_runtime;

-- +goose Down
DROP FUNCTION fulfillment.clear_live_location_session(uuid,bigint,uuid);
