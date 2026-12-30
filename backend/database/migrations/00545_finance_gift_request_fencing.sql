-- +goose Up
CREATE TABLE finance.gift_credit_requests (
    request_id uuid PRIMARY KEY,
    subject uuid NOT NULL,
    actor bigint,
    command jsonb NOT NULL,
    rejected_status integer CHECK (rejected_status IN (400, 403, 404, 409))
);

CREATE INDEX gift_credit_events_request_idx ON finance.gift_credit_events (request_id);

ALTER FUNCTION finance.issue_gift_credit(uuid, uuid, bigint, bigint, bigint, text, bigint[]) RENAME TO issue_gift_credit_unfenced;
ALTER FUNCTION finance.verify_gift_credit_recipient(uuid, bigint, uuid, bigint) RENAME TO verify_gift_credit_recipient_unfenced;
ALTER FUNCTION finance.redeem_gift_credit(uuid, bigint, uuid, bigint, bigint, bigint) RENAME TO redeem_gift_credit_unfenced;
ALTER FUNCTION finance.cancel_gift_credit(uuid, bigint, uuid, text) RENAME TO cancel_gift_credit_unfenced;

-- +goose StatementBegin
DO $$
BEGIN
    EXECUTE 'REVOKE ALL ON FUNCTION finance.issue_gift_credit_unfenced(uuid, uuid, bigint, bigint, bigint, text, bigint[]) FROM scope_runtime';
    EXECUTE 'REVOKE ALL ON FUNCTION finance.verify_gift_credit_recipient_unfenced(uuid, bigint, uuid, bigint) FROM scope_runtime';
    EXECUTE 'REVOKE ALL ON FUNCTION finance.redeem_gift_credit_unfenced(uuid, bigint, uuid, bigint, bigint, bigint) FROM scope_runtime';
    EXECUTE 'REVOKE ALL ON FUNCTION finance.cancel_gift_credit_unfenced(uuid, bigint, uuid, text) FROM scope_runtime';
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.execute_gift_credit_request(subject uuid, request_key uuid, operation text, gift_id bigint, recipient_id bigint, amount bigint, discount bigint, currency_code text, eligible_stores bigint[], store_id bigint, order_id bigint, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    previous finance.gift_credit_requests%ROWTYPE;
    legacy finance.gift_credit_events%ROWTYPE;
    actor bigint;
    target finance.gift_credits%ROWTYPE;
    is_operator boolean;
    payload jsonb;
    result jsonb;
BEGIN
    IF subject IS NULL OR request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RETURN '503'::jsonb;
    END IF;
    payload := jsonb_build_array(operation, gift_id, recipient_id, amount, discount,
        currency_code, eligible_stores, store_id, order_id, reason);
    PERFORM pg_advisory_xact_lock(hashtextextended('finance:gift-request:' || request_key::text, 0));
    SELECT l.person_id INTO actor FROM identity.identity_links l WHERE l.provider_subject = subject FOR SHARE OF l;
    SELECT * INTO previous FROM finance.gift_credit_requests WHERE request_id = request_key;
    IF FOUND THEN
        IF previous.subject <> subject OR previous.command <> payload THEN RETURN '503'::jsonb; END IF;
        IF previous.actor IS DISTINCT FROM actor THEN RETURN '503'::jsonb; END IF;
        IF previous.rejected_status IS NOT NULL THEN
            -- Recheck the caller's current authority before reporting a stored outcome.
            IF actor IS NULL THEN RETURN to_jsonb(previous.rejected_status); END IF;
            IF operation <> 'issue' THEN
                SELECT * INTO target FROM finance.gift_credits WHERE id = gift_id FOR SHARE;
                IF FOUND THEN
                    SELECT EXISTS (SELECT FROM operators.operators
                        WHERE person_id = actor AND state = 'active') INTO is_operator;
                    IF NOT coalesce(is_operator OR CASE operation
                        WHEN 'confirm' THEN actor = target.payer_person_id OR actor = recipient_id
                        WHEN 'redeem' THEN actor = target.recipient_person_id
                        WHEN 'cancel' THEN actor = target.payer_person_id
                        ELSE false END, false)
                    THEN RETURN '403'::jsonb; END IF;
                END IF;
            END IF;
            RETURN to_jsonb(previous.rejected_status);
        END IF;
    END IF;

    IF previous.request_id IS NULL THEN
        -- Historical events cannot safely be reused for a different command.
        SELECT * INTO legacy FROM finance.gift_credit_events WHERE request_id = request_key;
        IF FOUND THEN
            IF legacy.actor_person_id IS DISTINCT FROM actor
                OR NOT coalesce(CASE operation
                    WHEN 'issue' THEN legacy.event_kind IN ('issued_pending', 'issued_active')
                    WHEN 'confirm' THEN legacy.gift_credit_id = gift_id AND legacy.event_kind = 'recipient_verified'
                    WHEN 'redeem' THEN legacy.gift_credit_id = gift_id AND legacy.event_kind = 'redeemed'
                    WHEN 'cancel' THEN legacy.gift_credit_id = gift_id
                        AND legacy.event_kind IN ('cancelled_full_refund', 'exceptional_review_opened')
                        AND legacy.reason IS NOT DISTINCT FROM nullif(btrim(reason), '')
                    ELSE false END, false)
                OR (SELECT count(*) FROM finance.gift_credit_events WHERE request_id = request_key) <> 1
            THEN RETURN '503'::jsonb; END IF;
        END IF;
    END IF;

    CASE operation
        WHEN 'issue' THEN
            result := finance.issue_gift_credit_unfenced(subject, request_key, recipient_id,
                amount, discount, currency_code, eligible_stores);
        WHEN 'confirm' THEN
            result := finance.verify_gift_credit_recipient_unfenced(subject, gift_id, request_key, recipient_id);
        WHEN 'redeem' THEN
            result := finance.redeem_gift_credit_unfenced(subject, gift_id, request_key, amount, store_id, order_id);
        WHEN 'cancel' THEN
            result := finance.cancel_gift_credit_unfenced(subject, gift_id, request_key, reason);
        ELSE RETURN '503'::jsonb;
    END CASE;

    IF previous.request_id IS NULL THEN
        IF result IN ('400'::jsonb, '403'::jsonb, '404'::jsonb, '409'::jsonb)
           AND EXISTS (SELECT FROM finance.gift_credit_events WHERE request_id = request_key) THEN
            -- A pre-fence command may have committed.
            RETURN '503'::jsonb;
        END IF;
        INSERT INTO finance.gift_credit_requests(request_id, subject, actor, command, rejected_status)
        VALUES (request_key, subject, actor, payload,
            CASE WHEN result IN ('400'::jsonb, '403'::jsonb, '404'::jsonb, '409'::jsonb)
                THEN (result::text)::integer ELSE NULL END);
    ELSIF result IN ('400'::jsonb, '403'::jsonb, '404'::jsonb, '409'::jsonb) THEN
        -- A previously successful command cannot be classified as rejected.
        RETURN '503'::jsonb;
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.execute_gift_credit_request(subject uuid, request_key uuid, operation text, gift_id bigint, recipient_id bigint, amount bigint, discount bigint, currency_code text, eligible_stores bigint[], store_id bigint, order_id bigint, reason text) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
    SELECT finance.execute_gift_credit_request(subject, request_key, 'issue', NULL, p_recipient_person_id, p_amount_minor, p_discount_minor, p_currency, p_eligible_store_ids, NULL, NULL, NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.issue_gift_credit(subject uuid, request_key uuid, p_recipient_person_id bigint, p_amount_minor bigint, p_discount_minor bigint, p_currency text, p_eligible_store_ids bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.verify_gift_credit_recipient(subject uuid, p_gift_credit_id bigint, request_key uuid, p_recipient_person_id bigint) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
    SELECT finance.execute_gift_credit_request(subject, request_key, 'confirm', p_gift_credit_id, p_recipient_person_id, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.verify_gift_credit_recipient(subject uuid, p_gift_credit_id bigint, request_key uuid, p_recipient_person_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.verify_gift_credit_recipient(subject uuid, p_gift_credit_id bigint, request_key uuid, p_recipient_person_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.redeem_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_amount_minor bigint, p_store_id bigint, p_order_id bigint) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
    SELECT finance.execute_gift_credit_request(subject, request_key, 'redeem', p_gift_credit_id, NULL, p_amount_minor, NULL, NULL, NULL, p_store_id, p_order_id, NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.redeem_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_amount_minor bigint, p_store_id bigint, p_order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.redeem_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_amount_minor bigint, p_store_id bigint, p_order_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.cancel_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_reason text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
    SELECT finance.execute_gift_credit_request(subject, request_key, 'cancel', p_gift_credit_id, NULL, NULL, NULL, NULL, NULL, NULL, NULL, p_reason);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cancel_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.cancel_gift_credit(subject uuid, p_gift_credit_id bigint, request_key uuid, p_reason text) TO scope_runtime;
