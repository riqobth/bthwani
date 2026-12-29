-- Publish the initial synthetic staff policy only when no Operator decision exists.
DO $$
DECLARE reviewer uuid; receipt jsonb;
BEGIN
    -- Seed only an unpublished policy. Preserve subsequent Operator decisions on replay.
    IF (identity.staff_policy_json()->>'version')::bigint=0 THEN
        SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
          JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
        receipt:=identity.staff_request(reviewer,'publish',NULL,NULL,jsonb_build_object(
          'requestId','00000000-0000-4000-8000-00000000d016','expectedVersion',0,
          'roles',jsonb_build_array('manager'),'maximumInvitationSeconds',3600,'maximumAccessSeconds',86400));
        IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Market staff policy failed';
        END IF;
    END IF;
END $$;
