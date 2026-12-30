BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (938201),(938202),(938203);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000938201',938201),
 ('00000000-0000-4000-8000-000000938202',938202),
 ('00000000-0000-4000-8000-000000938203',938203);
SET LOCAL session_replication_role=origin;
DO $$
DECLARE payer uuid:='00000000-0000-4000-8000-000000938201';
 recipient uuid:='00000000-0000-4000-8000-000000938202';
 other uuid:='00000000-0000-4000-8000-000000938203';
 k uuid:='00000000-0000-4000-8000-000000938211';
 gift bigint; account bigint; doc jsonb; before_entries bigint; i integer;
 bucket timestamptz; admitted boolean; limited jsonb; global_attempts integer; other_result jsonb;
BEGIN
 IF finance.admit_gift_invitation_claim('00000000-0000-4000-8000-000000000000') IS DISTINCT FROM '403'::jsonb
 THEN RAISE EXCEPTION 'Unlinked admission allowed'; END IF;
 LOOP
  BEGIN
   bucket:=date_trunc('minute',clock_timestamp());
   DELETE FROM finance.gift_invitation_limits WHERE actor_id IN (0,938202,938203);
   admitted:=true;
   FOR i IN 1..30 LOOP
    IF finance.admit_gift_invitation_claim(recipient) IS DISTINCT FROM 'true'::jsonb THEN admitted:=false; END IF;
   END LOOP;
   limited:=finance.admit_gift_invitation_claim(recipient);
   SELECT attempts INTO global_attempts FROM finance.gift_invitation_limits WHERE actor_id=0;
   other_result:=finance.admit_gift_invitation_claim(other);
   IF date_trunc('minute',clock_timestamp())<>bucket THEN
    RAISE EXCEPTION USING ERRCODE='ZX001', MESSAGE='Minute changed';
   END IF;
   IF NOT admitted OR limited IS DISTINCT FROM '429'::jsonb OR global_attempts IS DISTINCT FROM 30
   OR other_result IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'Admission isolation failed'; END IF;
   EXIT;
  EXCEPTION WHEN SQLSTATE 'ZX001' THEN
   NULL;
  END;
 END LOOP;
 -- A delayed admission must not reset a newer window at either limit.
 bucket:=date_trunc('minute',clock_timestamp())+interval '1 minute';
 DELETE FROM finance.gift_invitation_limits WHERE actor_id IN (0,938202);
 INSERT INTO finance.gift_invitation_limits VALUES (938202,bucket,30);
 limited:=finance.admit_gift_invitation_claim(recipient);
 IF limited IS DISTINCT FROM '429'::jsonb
 OR NOT EXISTS(SELECT FROM finance.gift_invitation_limits WHERE actor_id=938202 AND window_start=bucket AND attempts=31)
 THEN RAISE EXCEPTION 'Older person window reset'; END IF;
 DELETE FROM finance.gift_invitation_limits WHERE actor_id=938202;
 INSERT INTO finance.gift_invitation_limits VALUES (0,bucket,3000);
 limited:=finance.admit_gift_invitation_claim(recipient);
 IF limited IS DISTINCT FROM '429'::jsonb
 OR NOT EXISTS(SELECT FROM finance.gift_invitation_limits WHERE actor_id=0 AND window_start=bucket AND attempts=3001)
 THEN RAISE EXCEPTION 'Older global window reset'; END IF;
 account:=finance.ensure_account('customer',938201,'available','YER');
 UPDATE finance.accounts SET balance_minor=1000 WHERE id=account;
 doc:=finance.issue_gift_credit(payer,gen_random_uuid(),NULL,100,0,'YER',NULL);
 gift:=(doc->>'id')::bigint;
 SELECT count(*) INTO before_entries FROM finance.journal_entries;
 IF finance.issue_gift_credit_invitation(other,gift,k,repeat('a',64)) IS DISTINCT FROM '404'::jsonb
 OR finance.issue_gift_credit_invitation(payer,gift,k,repeat('a',64)) IS DISTINCT FROM '{"issued":true}'::jsonb
 OR finance.issue_gift_credit_invitation(payer,gift,k,repeat('b',64)) IS DISTINCT FROM '{"issued":false}'::jsonb
 THEN RAISE EXCEPTION 'Invitation issue or replay failed'; END IF;
 IF finance.verify_gift_credit_recipient(payer,gift,gen_random_uuid(),938202) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Unclaimed invitation bypassed consent'; END IF;
 IF finance.issue_gift_credit_invitation(payer,gift,gen_random_uuid(),repeat('b',64)) IS DISTINCT FROM '{"issued":true}'::jsonb
 OR finance.claim_gift_credit_invitation(recipient,repeat('a',64)) IS DISTINCT FROM '404'::jsonb
 OR finance.claim_gift_credit_invitation(payer,repeat('b',64)) IS DISTINCT FROM '404'::jsonb
 OR finance.claim_gift_credit_invitation(recipient,repeat('b',64)) IS DISTINCT FROM jsonb_build_object('giftId',gift)
 OR finance.claim_gift_credit_invitation(recipient,repeat('b',64)) IS DISTINCT FROM jsonb_build_object('giftId',gift)
 OR finance.claim_gift_credit_invitation(other,repeat('b',64)) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Invitation rotation or claim failed'; END IF;
 IF (SELECT balance_minor FROM finance.accounts WHERE id=account) IS DISTINCT FROM 1000
 OR (SELECT count(*) FROM finance.journal_entries) IS DISTINCT FROM before_entries
 OR NOT EXISTS(SELECT FROM finance.gift_credits WHERE id=gift AND recipient_person_id IS NULL
   AND NOT recipient_verified AND NOT payer_debited AND state='pending_recipient_verification')
 OR finance.read_gift_credit(recipient,gift) IS DISTINCT FROM '403'::jsonb
 OR jsonb_array_length(finance.read_my_gift_credits(recipient,NULL)->'credits') IS DISTINCT FROM 0
 OR finance.read_gift_credit(payer,gift)->>'recipientPersonId' IS DISTINCT FROM '938202'
 OR finance.verify_gift_credit_recipient(payer,gift,gen_random_uuid(),938203) IS DISTINCT FROM '409'::jsonb
 OR finance.issue_gift_credit_invitation(payer,gift,gen_random_uuid(),repeat('c',64)) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Claim changed funds or allowed replacement'; END IF;
 doc:=finance.verify_gift_credit_recipient(payer,gift,gen_random_uuid(),938202);
 IF doc->>'state' IS DISTINCT FROM 'active' OR (SELECT balance_minor FROM finance.accounts WHERE id=account) IS DISTINCT FROM 900
 OR finance.claim_gift_credit_invitation(recipient,repeat('b',64)) IS DISTINCT FROM jsonb_build_object('giftId',gift)
 THEN RAISE EXCEPTION 'Payer confirmation or claim recovery failed'; END IF;
 -- Cancellation prevents a pending invitation from being claimed.
 doc:=finance.issue_gift_credit(payer,gen_random_uuid(),NULL,100,0,'YER',NULL);
 gift:=(doc->>'id')::bigint;
 PERFORM finance.issue_gift_credit_invitation(payer,gift,gen_random_uuid(),repeat('d',64));
 PERFORM finance.cancel_gift_credit(payer,gift,gen_random_uuid(),NULL);
 IF finance.claim_gift_credit_invitation(other,repeat('d',64)) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Cancelled gift could be claimed'; END IF;
 doc:=finance.issue_gift_credit(payer,gen_random_uuid(),938202,100,0,'YER',NULL);
 gift:=(doc->>'id')::bigint;
 IF finance.verify_gift_credit_recipient(payer,gift,gen_random_uuid(),938202) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Preselected recipient bypassed verification'; END IF;
 IF finance.issue_gift_credit_invitation(payer,gift,gen_random_uuid(),repeat('e',64)) IS DISTINCT FROM '{"issued":true}'::jsonb
 THEN RAISE EXCEPTION 'Preselected invitation failed'; END IF;
 IF finance.claim_gift_credit_invitation(other,repeat('e',64)) IS DISTINCT FROM '404'::jsonb
 OR finance.claim_gift_credit_invitation(recipient,repeat('e',64)) IS DISTINCT FROM jsonb_build_object('giftId',gift)
 THEN RAISE EXCEPTION 'Preselected recipient bypassed verified invitation'; END IF;
 UPDATE identity.identity_links SET provider_subject='00000000-0000-4000-8000-000000938204'
 WHERE provider_subject=recipient;
 IF finance.verify_gift_credit_recipient(payer,gift,gen_random_uuid(),938202) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Revoked provider link allowed funding'; END IF;
 IF finance.claim_gift_credit_invitation('00000000-0000-4000-8000-000000938204',repeat('e',64))
 IS DISTINCT FROM jsonb_build_object('giftId',gift)
 THEN RAISE EXCEPTION 'Verified recipient could not recover claim after relinking'; END IF;
 doc:=finance.verify_gift_credit_recipient(payer,gift,gen_random_uuid(),938202);
 IF doc->>'state' IS DISTINCT FROM 'active'
 THEN RAISE EXCEPTION 'Recovered claim could not be funded'; END IF;
END $$;
ROLLBACK;
