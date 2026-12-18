-- +goose Up
CREATE TABLE support.notifications (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 case_id bigint NOT NULL REFERENCES support.cases(id),
 customer_id bigint NOT NULL REFERENCES identity.people(id),
 kind text NOT NULL CHECK (kind IN ('reply','resolved')),
 message_id bigint REFERENCES support.messages(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 read_at timestamptz,
 CHECK ((kind='reply' AND message_id IS NOT NULL) OR (kind='resolved' AND message_id IS NULL)),
 UNIQUE(message_id)
);
CREATE UNIQUE INDEX support_notification_resolution_idx ON support.notifications(case_id) WHERE kind='resolved';
CREATE INDEX support_notification_unread_idx ON support.notifications(customer_id,id DESC) WHERE read_at IS NULL;
REVOKE ALL ON support.notifications FROM PUBLIC,scope_runtime;
REVOKE ALL ON SEQUENCE support.notifications_id_seq FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION support.notify_reply() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NEW.role='operator' THEN
  INSERT INTO support.notifications(case_id,customer_id,kind,message_id)
  SELECT id,customer_id,'reply',NEW.id FROM support.cases WHERE id=NEW.case_id;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER support_notify_reply AFTER INSERT ON support.messages
 FOR EACH ROW EXECUTE FUNCTION support.notify_reply();
-- +goose StatementBegin
CREATE FUNCTION support.notify_resolution() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF OLD.state='open' AND NEW.state='resolved' THEN
  INSERT INTO support.notifications(case_id,customer_id,kind) VALUES(NEW.id,NEW.customer_id,'resolved');
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER support_notify_resolution AFTER UPDATE OF state ON support.cases
 FOR EACH ROW EXECUTE FUNCTION support.notify_resolution();
-- +goose StatementBegin
CREATE FUNCTION support.unread_notifications(subject uuid,before_id bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION support.read_notification(subject uuid,target bigint) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION support.notify_reply(),support.notify_resolution(),support.unread_notifications(uuid,bigint),
 support.read_notification(uuid,bigint) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION support.unread_notifications(uuid,bigint),support.read_notification(uuid,bigint) TO scope_runtime;
