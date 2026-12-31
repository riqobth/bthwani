-- +goose Up
-- Pending work is derived from the reservation owner. No customer contact is exposed.
-- +goose StatementBegin
CREATE FUNCTION notifications.reservation_attention(subject uuid,target_store bigint) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF target_store IS NULL OR target_store NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 IF reservations.store_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 RETURN jsonb_build_object('pendingCount',(SELECT count(*) FROM reservations.reservations
  WHERE store_id=target_store AND state='requested' AND starts_at>clock_timestamp()));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.reservation_attention(subject uuid,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.reservation_attention(subject uuid,target_store bigint) TO scope_runtime;
