-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION notifications.authorize_android(job bigint, lease uuid, sent_token text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT EXISTS(
      SELECT 1 FROM notifications.order_push_queue q
      JOIN notifications.android_devices d ON d.installation_id=q.installation_id
      WHERE q.id=job AND q.lease_id=lease AND q.lease_until>statement_timestamp()
        AND d.token=sent_token
        AND ((q.message_id IS NOT NULL AND EXISTS(SELECT 1 FROM commerce.order_messages m
              WHERE m.id=q.message_id AND notifications.can_receive(d,m)))
          OR (q.offer_order_id IS NOT NULL AND notifications.can_receive_offer(d,q.offer_order_id,q.offer_expires_at)))
    );
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION notifications.claim_android(lease uuid)
RETURNS TABLE(job_id bigint, token text, attempts integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    DELETE FROM notifications.android_devices WHERE updated_at<=clock_timestamp()-interval '30 days';
    DELETE FROM notifications.order_push_queue q
      WHERE (q.attempts>=5 AND (q.lease_until IS NULL OR q.lease_until<clock_timestamp()))
       OR NOT EXISTS(SELECT 1 FROM notifications.android_devices d
        WHERE d.installation_id=q.installation_id AND
          ((q.message_id IS NOT NULL AND EXISTS(SELECT 1 FROM commerce.order_messages m
              WHERE m.id=q.message_id AND notifications.can_receive(d,m)))
           OR (q.offer_order_id IS NOT NULL AND notifications.can_receive_offer(d,q.offer_order_id,q.offer_expires_at))));
    RETURN QUERY
    WITH candidates AS (
      SELECT q.id FROM notifications.order_push_queue q
       WHERE q.available_at<=clock_timestamp() AND q.attempts<5
         AND (q.lease_until IS NULL OR q.lease_until<clock_timestamp())
       ORDER BY q.id FOR UPDATE SKIP LOCKED LIMIT 20
    ), claimed AS (
      UPDATE notifications.order_push_queue q SET lease_id=lease,lease_until=clock_timestamp()+interval '2 minutes',
        attempts=q.attempts+1 FROM candidates c WHERE q.id=c.id RETURNING q.*
    )
    SELECT c.id,d.token,c.attempts FROM claimed c JOIN notifications.android_devices d ON d.installation_id=c.installation_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.authorize_android(bigint,uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION notifications.authorize_android(bigint,uuid,text) TO scope_runtime;
-- +goose Down
-- Forward recovery preserves queued jobs and registrations.
