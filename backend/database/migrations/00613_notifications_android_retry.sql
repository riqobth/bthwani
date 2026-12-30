-- +goose Up
DROP FUNCTION notifications.finish_android(bigint,uuid,text,text);

-- +goose StatementBegin
CREATE FUNCTION notifications.finish_android(job bigint, lease uuid, sent_token text, outcome text, delay_seconds integer) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE installation uuid; attempt integer;
BEGIN
    IF outcome IS NULL OR outcome NOT IN ('sent','invalid','rejected','retry') OR delay_seconds IS NULL
       OR delay_seconds NOT BETWEEN 0 AND 3600 THEN
      RAISE EXCEPTION 'invalid push outcome or delay';
    END IF;
    SELECT q.installation_id,q.attempts INTO installation,attempt FROM notifications.order_push_queue q
      WHERE q.id=job AND q.lease_id=lease FOR UPDATE;
    IF NOT FOUND THEN RETURN; END IF;
    IF outcome='invalid' THEN
      DELETE FROM notifications.android_devices WHERE installation_id=installation AND token=sent_token;
      -- A token may have rotated while the provider request was in flight.
      IF NOT FOUND THEN
        outcome := 'retry';
        delay_seconds := greatest(delay_seconds,15);
      END IF;
    END IF;
    IF outcome IN ('sent','invalid','rejected') OR attempt>=5 THEN
      DELETE FROM notifications.order_push_queue WHERE id=job;
    ELSE
      UPDATE notifications.order_push_queue SET lease_id=NULL,lease_until=NULL,
        available_at=clock_timestamp()+make_interval(secs=>delay_seconds) WHERE id=job;
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.finish_android(job bigint, lease uuid, sent_token text, outcome text, delay_seconds integer) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.finish_android(job bigint, lease uuid, sent_token text, outcome text, delay_seconds integer) TO scope_runtime;
