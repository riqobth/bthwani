-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION merchants.staff_epoch_owner_change() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE sid bigint; mid bigint;
BEGIN
 IF TG_TABLE_NAME='store_owners' THEN
  IF TG_OP='DELETE' THEN sid:=OLD.store_id; ELSE sid:=NEW.store_id; END IF;
  PERFORM identity.bump_staff_epoch(sid);
 ELSIF TG_TABLE_NAME='merchants' THEN
  IF OLD.state IS DISTINCT FROM NEW.state OR OLD.person_id IS DISTINCT FROM NEW.person_id THEN
   mid:=NEW.id;
   FOR sid IN SELECT store_id FROM merchants.store_owners WHERE merchant_id=mid ORDER BY store_id
   LOOP PERFORM identity.bump_staff_epoch(sid); END LOOP;
  END IF;
 END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.staff_epoch_owner_change() FROM PUBLIC;
CREATE TRIGGER staff_epoch_owner_change AFTER INSERT OR UPDATE OR DELETE ON merchants.store_owners
 FOR EACH ROW EXECUTE FUNCTION merchants.staff_epoch_owner_change();
CREATE TRIGGER staff_epoch_merchant_change AFTER UPDATE ON merchants.merchants
 FOR EACH ROW EXECUTE FUNCTION merchants.staff_epoch_owner_change();
