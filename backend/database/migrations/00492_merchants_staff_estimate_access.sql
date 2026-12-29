-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.store_preparation_estimate_actor(subject uuid,store_id bigint) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint;
BEGIN
 -- Match checkout lock ordering before acquiring Store or estimate locks.
 SELECT p.id INTO actor FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
 WHERE l.provider_subject=subject FOR KEY SHARE OF p FOR SHARE OF l;
 IF actor IS NULL OR identity.lock_staff_epoch(store_id) IS NULL THEN RETURN NULL; END IF;
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF identity.current_staff_owner(store_id)=actor THEN RETURN actor; END IF;
 RETURN identity.authorized_store_staff(subject,store_id,'manager');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_preparation_estimate_actor(subject uuid,store_id bigint) FROM PUBLIC;
