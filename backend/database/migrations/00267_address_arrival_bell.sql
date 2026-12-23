-- +goose Up
CREATE TABLE notifications.address_arrival_bells (
 address_id bigint PRIMARY KEY REFERENCES geography.customer_addresses(id) ON DELETE CASCADE,
 mode text NOT NULL CHECK (mode IN ('sound','vibrate','silent')),
 quiet_start integer,
 quiet_end integer,
 revision bigint NOT NULL CHECK (revision>0),
 CHECK ((quiet_start IS NULL AND quiet_end IS NULL) OR
        (quiet_start IS NOT NULL AND quiet_end IS NOT NULL AND quiet_start BETWEEN 0 AND 1439
         AND quiet_end BETWEEN 0 AND 1439 AND quiet_start<>quiet_end))
);
REVOKE ALL ON notifications.address_arrival_bells FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION notifications.customer_address_bell(subject uuid,target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce((
  SELECT jsonb_build_object('mode',coalesce(b.mode,'sound'),'quietStartMinute',b.quiet_start,
   'quietEndMinute',b.quiet_end,'revision',coalesce(b.revision,0)::text)
  FROM geography.customer_addresses a
  JOIN identity.identity_links l ON l.person_id=a.person_id AND l.provider_subject=subject
  LEFT JOIN notifications.address_arrival_bells b ON b.address_id=a.id
  WHERE a.id=target
 ),'404'::jsonb);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION notifications.set_customer_address_bell(subject uuid,target bigint,expected bigint,
 requested_mode text,quiet_start integer,quiet_end integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE current_revision bigint;
BEGIN
 IF expected IS NULL OR expected<0 OR expected=9223372036854775807 OR requested_mode IS NULL OR requested_mode NOT IN ('sound','vibrate','silent')
  OR (quiet_start IS NULL)<>(quiet_end IS NULL)
  OR (quiet_start IS NOT NULL AND (quiet_start NOT BETWEEN 0 AND 1439 OR quiet_end NOT BETWEEN 0 AND 1439 OR quiet_start=quiet_end))
 THEN RETURN '400'::jsonb; END IF;
 PERFORM 1 FROM geography.customer_addresses a JOIN identity.identity_links l ON l.person_id=a.person_id
 WHERE a.id=target AND l.provider_subject=subject FOR UPDATE OF a FOR SHARE OF l;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT b.revision INTO current_revision FROM notifications.address_arrival_bells b WHERE b.address_id=target;
 IF coalesce(current_revision,0)<>expected THEN RETURN '409'::jsonb; END IF;
 INSERT INTO notifications.address_arrival_bells(address_id,mode,quiet_start,quiet_end,revision)
 VALUES(target,requested_mode,quiet_start,quiet_end,expected+1)
 ON CONFLICT(address_id) DO UPDATE SET mode=excluded.mode,quiet_start=excluded.quiet_start,
  quiet_end=excluded.quiet_end,revision=excluded.revision;
 RETURN notifications.customer_address_bell(subject,target);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.customer_address_bell(uuid,bigint),
 notifications.set_customer_address_bell(uuid,bigint,bigint,text,integer,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION notifications.customer_address_bell(uuid,bigint),
 notifications.set_customer_address_bell(uuid,bigint,bigint,text,integer,integer) TO scope_runtime;
-- +goose Down
-- Forward recovery preserves Customer preferences.
