-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION support.notification_history(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,false);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT * FROM support.notifications WHERE customer_id=v_actor
  AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
 'id',id,'caseId',case_id,'kind',kind,'createdAt',created_at,'read',read_at IS NOT NULL) ORDER BY id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),
 'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.notification_history(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.notification_history(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.notify_reply() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NEW.role='operator' THEN
  INSERT INTO support.notifications(case_id,customer_id,kind,message_id)
  SELECT id,customer_id,'reply',NEW.id FROM support.cases WHERE id=NEW.case_id;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.notify_reply() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.notify_resolution() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF OLD.state='open' AND NEW.state='resolved' THEN
  INSERT INTO support.notifications(case_id,customer_id,kind) VALUES(NEW.id,NEW.customer_id,'resolved');
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.notify_resolution() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.read_notification(subject uuid, target bigint) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint;
BEGIN
 v_actor:=support.actor(subject,false);
 IF v_actor IS NULL THEN RETURN 404; END IF;
 UPDATE support.notifications SET read_at=coalesce(read_at,clock_timestamp()) WHERE id=target AND customer_id=v_actor;
 IF NOT FOUND THEN RETURN 404; END IF;
 RETURN 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.read_notification(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_notification(subject uuid, target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.unread_notifications(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,false);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT * FROM support.notifications WHERE customer_id=v_actor AND read_at IS NULL
 AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'caseId',case_id,
 'kind',kind,'createdAt',created_at) ORDER BY id DESC) FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),
 'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.unread_notifications(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.unread_notifications(subject uuid, before_id bigint) TO scope_runtime;
