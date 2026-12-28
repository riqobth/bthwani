-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_maintenance_reminder(subject uuid, write_reminder boolean, expected bigint, due date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE captain bigint; r fulfillment.captain_maintenance_reminders%ROWTYPE;
BEGIN
 SELECT c.person_id INTO captain FROM identity.identity_links l
 JOIN fulfillment.captains c ON c.person_id=l.person_id AND c.active
 WHERE l.provider_subject=subject FOR SHARE OF l,c;
 IF captain IS NULL THEN RETURN NULL; END IF;
 IF write_reminder IS NULL THEN RETURN '400'::jsonb; END IF;
 IF write_reminder THEN
  IF expected IS NULL OR expected<0 OR (due IS NOT NULL AND due NOT BETWEEN DATE '1900-01-01' AND DATE '2090-12-31')
   THEN RETURN '400'::jsonb; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain.reminder:'||captain::text,0));
 END IF;
 SELECT * INTO r FROM fulfillment.captain_maintenance_reminders WHERE captain_person_id=captain;
 IF write_reminder THEN
  IF coalesce(r.revision,0)<>expected THEN
   -- Repeating the same change after a lost response has no additional effect.
   IF r.revision IS DISTINCT FROM expected+1 OR r.next_due IS DISTINCT FROM due THEN RETURN '409'::jsonb; END IF;
  ELSIF r.revision IS NULL THEN
   INSERT INTO fulfillment.captain_maintenance_reminders VALUES(captain,due,1) RETURNING * INTO r;
  ELSIF r.next_due IS DISTINCT FROM due THEN
   UPDATE fulfillment.captain_maintenance_reminders SET next_due=due,revision=revision+1
    WHERE captain_person_id=captain RETURNING * INTO r;
  END IF;
 END IF;
 RETURN jsonb_build_object('captainPersonId',captain,'revision',coalesce(r.revision,0),
  'nextDue',to_char(r.next_due,'YYYY-MM-DD'));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_maintenance_reminder(subject uuid, write_reminder boolean, expected bigint, due date) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.captain_maintenance_reminder(subject uuid, write_reminder boolean, expected bigint, due date) TO scope_runtime;
