-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION identity.staff_epoch_identity_change() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE sid bigint; person bigint;
BEGIN
 IF TG_TABLE_NAME='store_access_grants' THEN
  IF TG_OP='DELETE' THEN sid:=OLD.store_id; person:=OLD.person_id;
  ELSE sid:=NEW.store_id; person:=NEW.person_id; END IF;
  IF EXISTS(SELECT FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id
   WHERE o.store_id=sid AND m.person_id=person) THEN PERFORM identity.bump_staff_epoch(sid); END IF;
 ELSE
  IF TG_OP='DELETE' THEN person:=OLD.person_id; ELSE person:=NEW.person_id; END IF;
  FOR sid IN SELECT o.store_id FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id
   WHERE m.person_id=person ORDER BY o.store_id
  LOOP PERFORM identity.bump_staff_epoch(sid); END LOOP;
  -- A removed identity cannot regain an accepted grant through later relinking.
  IF TG_OP IN ('DELETE','UPDATE') THEN
   DELETE FROM identity.staff_recipient_codes WHERE person_id=OLD.person_id;
   FOR sid IN SELECT DISTINCT store_id FROM identity.staff_invitations WHERE person_id=OLD.person_id ORDER BY store_id
   LOOP
    PERFORM identity.lock_staff_epoch(sid);
    UPDATE identity.staff_invitations SET decision='revoked',revision=revision+1,decided_at=clock_timestamp()
     WHERE store_id=sid AND person_id=OLD.person_id AND decision IN ('pending','accepted');
    UPDATE identity.staff_access a SET revoked_at=clock_timestamp() FROM identity.staff_invitations i
     WHERE a.invitation_id=i.id AND i.store_id=sid AND i.person_id=OLD.person_id AND a.revoked_at IS NULL;
   END LOOP;
  END IF;
 END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.staff_epoch_identity_change() FROM PUBLIC;
CREATE TRIGGER staff_epoch_access_change AFTER INSERT OR UPDATE OR DELETE ON identity.store_access_grants
 FOR EACH ROW EXECUTE FUNCTION identity.staff_epoch_identity_change();
CREATE TRIGGER staff_epoch_link_change AFTER INSERT OR UPDATE OR DELETE ON identity.identity_links
 FOR EACH ROW EXECUTE FUNCTION identity.staff_epoch_identity_change();
