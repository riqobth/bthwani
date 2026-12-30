-- +goose Up
CREATE TABLE finance.gift_credit_invitations (
 request_id uuid PRIMARY KEY CHECK (request_id <> '00000000-0000-0000-0000-000000000000'::uuid),
 gift_id bigint NOT NULL REFERENCES finance.gift_credits(id),
 payer_id bigint NOT NULL REFERENCES identity.people(id),
 token_hash text NOT NULL UNIQUE CHECK (token_hash ~ '^[0-9a-f]{64}$'),
 state text NOT NULL CHECK (state IN ('active','revoked','claimed')),
 claimant_id bigint REFERENCES identity.people(id),
 claimant_subject uuid,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK ((state='claimed') = (claimant_id IS NOT NULL)),
 CHECK ((state='claimed') = (claimant_subject IS NOT NULL))
);
CREATE UNIQUE INDEX gift_credit_invitation_current ON finance.gift_credit_invitations(gift_id)
 WHERE state IN ('active','claimed');
CREATE INDEX gift_credit_invitation_history ON finance.gift_credit_invitations(gift_id);
CREATE TABLE finance.gift_invitation_limits (
 actor_id bigint PRIMARY KEY, window_start timestamptz NOT NULL, attempts integer NOT NULL
);
CREATE INDEX gift_invitation_limits_window ON finance.gift_invitation_limits(window_start);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.gift_credit_json(g finance.gift_credits) RETURNS jsonb
    LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
    SELECT jsonb_build_object(
        'id', g.id,
        'requestId', g.request_id,
        'payerPersonId', g.payer_person_id,
        'recipientPersonId', coalesce(g.recipient_person_id, (SELECT i.claimant_id FROM finance.gift_credit_invitations i WHERE i.gift_id=g.id AND i.state='claimed')),
        'recipientVerified', g.recipient_verified,
        'invitationClaimed', EXISTS(SELECT FROM finance.gift_credit_invitations i WHERE i.gift_id=g.id AND i.state='claimed'),
        'amountMinor', g.amount_minor,
        'remainingMinor', g.remaining_minor,
        'discountMinor', g.discount_minor,
        'currency', g.currency,
        'noAutoExpiry', g.no_auto_expiry,
        'eligibleStoreIds', g.eligible_store_ids,
        'payerDebited', g.payer_debited,
        'state', g.state,
        'revision', g.revision,
        'createdAt', g.created_at,
        'updatedAt', g.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.gift_credit_json(g finance.gift_credits) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.issue_gift_credit_invitation(subject uuid, gift bigint, request_key uuid, hash text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; target finance.gift_credits%ROWTYPE; previous finance.gift_credit_invitations%ROWTYPE;
BEGIN
 IF subject IS NULL OR gift IS NULL OR gift NOT BETWEEN 1 AND 9007199254740991 OR request_key IS NULL
 OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR hash IS NULL OR hash !~ '^[0-9a-f]{64}$'
 THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('finance:gift-invitation:'||request_key::text,0));
 SELECT * INTO target FROM finance.gift_credits WHERE id=gift FOR UPDATE;
 IF NOT FOUND OR target.payer_person_id<>actor THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO previous FROM finance.gift_credit_invitations WHERE request_id=request_key;
 IF FOUND THEN
  IF previous.gift_id<>gift OR previous.payer_id<>actor THEN RETURN '409'::jsonb; END IF;
  RETURN '{"issued":false}'::jsonb;
 END IF;
 IF target.state<>'pending_recipient_verification'
 OR EXISTS(SELECT FROM finance.gift_credit_invitations WHERE gift_id=gift AND state='claimed')
 THEN RETURN '409'::jsonb; END IF;
 UPDATE finance.gift_credit_invitations SET state='revoked' WHERE gift_id=gift AND state='active';
 INSERT INTO finance.gift_credit_invitations(request_id,gift_id,payer_id,token_hash,state)
 VALUES(request_key,gift,actor,hash,'active');
 RETURN '{"issued":true}'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.issue_gift_credit_invitation(subject uuid, gift bigint, request_key uuid, hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.issue_gift_credit_invitation(subject uuid, gift bigint, request_key uuid, hash text) TO scope_runtime;

-- Admission is a separate short transaction, so gift locks never hold the global limit.
-- Per-person limits are checked before consuming global capacity.
-- +goose StatementBegin
CREATE FUNCTION finance.admit_gift_invitation_claim(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; bucket timestamptz; attempts integer;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 bucket:=date_trunc('minute',clock_timestamp());
 INSERT INTO finance.gift_invitation_limits VALUES(actor,bucket,1)
 ON CONFLICT(actor_id) DO UPDATE SET window_start=greatest(finance.gift_invitation_limits.window_start,excluded.window_start),
  attempts=CASE WHEN finance.gift_invitation_limits.window_start>=excluded.window_start
                THEN least(finance.gift_invitation_limits.attempts+1,31) ELSE 1 END
 RETURNING finance.gift_invitation_limits.attempts INTO attempts;
 IF attempts>30 THEN RETURN '429'::jsonb; END IF;
 INSERT INTO finance.gift_invitation_limits VALUES(0,bucket,1)
 ON CONFLICT(actor_id) DO UPDATE SET window_start=greatest(finance.gift_invitation_limits.window_start,excluded.window_start),
  attempts=CASE WHEN finance.gift_invitation_limits.window_start>=excluded.window_start
                THEN least(finance.gift_invitation_limits.attempts+1,3001) ELSE 1 END
 RETURNING finance.gift_invitation_limits.attempts INTO attempts;
 IF attempts>3000 THEN RETURN '429'::jsonb; END IF;
 DELETE FROM finance.gift_invitation_limits WHERE actor_id IN (
  SELECT actor_id FROM finance.gift_invitation_limits WHERE actor_id<>0 AND window_start<bucket-interval '2 minutes'
  ORDER BY window_start LIMIT 100 FOR UPDATE SKIP LOCKED
 );
 RETURN 'true'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.admit_gift_invitation_claim(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.admit_gift_invitation_claim(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.claim_gift_credit_invitation(subject uuid, hash text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; gift bigint; target finance.gift_credits%ROWTYPE;
 invitation finance.gift_credit_invitations%ROWTYPE;
BEGIN
 IF subject IS NULL OR hash IS NULL OR hash !~ '^[0-9a-f]{64}$' THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 SELECT gift_id INTO gift FROM finance.gift_credit_invitations WHERE token_hash=hash;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO target FROM finance.gift_credits WHERE id=gift FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO invitation FROM finance.gift_credit_invitations WHERE token_hash=hash FOR UPDATE;
 IF NOT FOUND OR invitation.state='revoked' OR target.payer_person_id=actor THEN RETURN '404'::jsonb; END IF;
 IF invitation.state='claimed' THEN
  IF invitation.claimant_id=actor THEN
   IF target.state='pending_recipient_verification' THEN
    UPDATE finance.gift_credit_invitations SET claimant_subject=subject WHERE request_id=invitation.request_id;
   END IF;
   RETURN jsonb_build_object('giftId',gift);
  END IF;
  RETURN '404'::jsonb;
 END IF;
 IF target.state<>'pending_recipient_verification'
 OR (target.recipient_person_id IS NOT NULL AND target.recipient_person_id<>actor)
 THEN RETURN '404'::jsonb; END IF;
 UPDATE finance.gift_credit_invitations SET state='claimed',claimant_id=actor,claimant_subject=subject WHERE request_id=invitation.request_id;
 UPDATE finance.gift_credits SET revision=revision+1,updated_at=clock_timestamp() WHERE id=gift;
 RETURN jsonb_build_object('giftId',gift);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.claim_gift_credit_invitation(subject uuid, hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.claim_gift_credit_invitation(subject uuid, hash text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.verify_gift_credit_recipient_unfenced(subject uuid, p_gift_credit_id bigint, request_key uuid, p_recipient_person_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    rec finance.gift_credits%ROWTYPE;
    v_src bigint;
    v_dst bigint;
    v_src_bal bigint;
    v_dst_bal bigint;
    v_entry bigint;
BEGIN
    IF subject IS NULL
        OR p_gift_credit_id IS NULL OR p_gift_credit_id NOT BETWEEN 1 AND 9007199254740991
        OR request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'
        OR p_recipient_person_id IS NULL OR p_recipient_person_id NOT BETWEEN 1 AND 9007199254740991
    THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE OF l;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;

    SELECT * INTO rec
    FROM finance.gift_credits
    WHERE id = p_gift_credit_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    IF actor <> rec.payer_person_id THEN
        RETURN '403'::jsonb;
    END IF;

    IF rec.recipient_person_id IS NOT NULL AND rec.recipient_person_id <> p_recipient_person_id THEN
        RETURN '409'::jsonb;
    END IF;

    IF EXISTS (
        SELECT FROM finance.gift_credit_events e
        WHERE e.gift_credit_id = p_gift_credit_id
          AND e.event_kind = 'recipient_verified'
          AND e.request_id = request_key
    ) THEN
        IF rec.recipient_person_id = p_recipient_person_id AND rec.recipient_verified THEN
            RETURN finance.gift_credit_json(rec);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    IF rec.state <> 'pending_recipient_verification' THEN
        RETURN '409'::jsonb;
    END IF;

    -- A verified claimant must still be linked to the same person at funding.
    IF NOT EXISTS (SELECT FROM finance.gift_credit_invitations i
                   JOIN identity.identity_links l ON l.person_id=i.claimant_id AND l.provider_subject=i.claimant_subject
                   WHERE i.gift_id=rec.id AND i.state='claimed' AND i.claimant_id=p_recipient_person_id
                   FOR SHARE OF l)
    THEN RETURN '409'::jsonb; END IF;

    IF NOT EXISTS (SELECT FROM identity.people WHERE id = p_recipient_person_id) THEN
        RETURN '404'::jsonb;
    END IF;

    PERFORM 1 FROM identity.identity_links WHERE person_id = p_recipient_person_id FOR SHARE;
    IF NOT FOUND THEN RETURN '409'::jsonb; END IF;

    v_src := finance.ensure_account('customer', rec.payer_person_id, 'available', rec.currency);
    v_dst := finance.ensure_account('platform', 0, 'escrow', rec.currency);
    PERFORM id FROM finance.accounts WHERE id IN (v_src, v_dst) ORDER BY id FOR UPDATE;
    SELECT balance_minor INTO v_src_bal FROM finance.accounts WHERE id = v_src;
    SELECT balance_minor INTO v_dst_bal FROM finance.accounts WHERE id = v_dst;
    IF v_src_bal < rec.amount_minor OR (v_dst_bal::numeric + rec.amount_minor) > 9007199254740991 THEN
        RETURN '409'::jsonb;
    END IF;

    v_entry := finance.next_entry(
        'gift_credit_issue:' || rec.id::text,
        'gift_credit_issue',
        rec.id,
        rec.currency,
        rec.amount_minor
    );
    INSERT INTO finance.postings(entry_id, account_id, amount_minor)
    VALUES (v_entry, v_src, -rec.amount_minor), (v_entry, v_dst, rec.amount_minor);
    UPDATE finance.accounts SET balance_minor = balance_minor - rec.amount_minor WHERE id = v_src;
    UPDATE finance.accounts SET balance_minor = balance_minor + rec.amount_minor WHERE id = v_dst;

    UPDATE finance.gift_credits
    SET recipient_person_id = p_recipient_person_id,
        recipient_verified = true,
        payer_debited = true,
        state = 'active',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = p_gift_credit_id
    RETURNING * INTO rec;

    INSERT INTO finance.gift_credit_events (
        gift_credit_id, request_id, event_kind, actor_person_id,
        amount_minor, remaining_after_minor, journal_entry_id
    ) VALUES (
        rec.id, request_key, 'recipient_verified', actor,
        rec.amount_minor, rec.remaining_minor, v_entry
    );

    RETURN finance.gift_credit_json(rec);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.verify_gift_credit_recipient_unfenced(subject uuid, p_gift_credit_id bigint, request_key uuid, p_recipient_person_id bigint) FROM PUBLIC;
