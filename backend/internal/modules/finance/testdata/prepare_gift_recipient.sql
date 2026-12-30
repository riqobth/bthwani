-- Synthetic provider verification is represented by the linked subject in SQL tests.
CREATE FUNCTION pg_temp.prepare_gift_recipient(payer uuid, gift bigint, recipient bigint)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE subject uuid; digest text;
BEGIN
 SELECT provider_subject INTO STRICT subject FROM identity.identity_links WHERE person_id=recipient;
 digest:=md5(gen_random_uuid()::text)||md5(gen_random_uuid()::text);
 IF finance.issue_gift_credit_invitation(payer,gift,gen_random_uuid(),digest) <> '{"issued":true}'::jsonb
 OR finance.claim_gift_credit_invitation(subject,digest)->>'giftId' IS DISTINCT FROM gift::text
 THEN RAISE EXCEPTION 'Could not prepare verified gift recipient'; END IF;
END;
$$;
