-- Explicit local scenario. Preserve subsequent shift edits on replay.
DO $$
DECLARE operator_subject uuid; captain_subject uuid; shift jsonb;
BEGIN
 SELECT l.provider_subject INTO STRICT operator_subject FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT provider_subject INTO STRICT captain_subject FROM identity.identity_links WHERE person_id=7102;
 IF EXISTS (SELECT FROM fulfillment.captain_shifts WHERE captain_person_id=7102 AND note='مناوبة التجربة المحلية') THEN
  RETURN;
 END IF;
 shift:=fulfillment.schedule_captain_shift(operator_subject,7102,clock_timestamp()-interval '1 hour',
  clock_timestamp()+interval '8 hours','مناوبة التجربة المحلية');
 IF shift->>'state' IS DISTINCT FROM 'scheduled' THEN RAISE EXCEPTION 'Synthetic shift scheduling failed'; END IF;
 shift:=fulfillment.transition_captain_shift(captain_subject,(shift->>'id')::bigint,1,'start');
 IF shift->>'state' IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'Synthetic shift start failed'; END IF;
END;
$$;
