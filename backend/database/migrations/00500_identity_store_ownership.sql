-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION identity.transfer_store_access(target_store bigint,old_person bigint,new_person bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp()
 WHERE store_id=target_store AND person_id=old_person AND revoked_at IS NULL;
 INSERT INTO identity.store_access_grants(store_id,person_id) VALUES(target_store,new_person)
 ON CONFLICT(person_id,store_id) DO UPDATE SET revoked_at=NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.transfer_store_access(target_store bigint,old_person bigint,new_person bigint) FROM PUBLIC;
