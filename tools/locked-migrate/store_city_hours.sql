-- Run inside a rolled-back transaction on the isolated migration fixture.
BEGIN;
INSERT INTO identity.people(id) VALUES (9000000000000);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000000338',9000000000000);
INSERT INTO merchants.stores(id,name) VALUES (9000000000000,'Synthetic city store');
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (9000000000000,9000000000000);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (9000000000000,9000000000000,'active');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (9000000000000,9000000000000);
INSERT INTO geography.cities(id,country_code,name,created_by)
VALUES (9000000000000,'YE','Synthetic city',9000000000000);
CREATE TEMP TABLE city_hours_probe(store_id bigint,handover_method text);
CREATE TRIGGER city_hours_probe BEFORE INSERT ON city_hours_probe
FOR EACH ROW EXECUTE FUNCTION commerce.enforce_store_city_hours();
-- +goose StatementBegin
CREATE FUNCTION pg_temp.city_hours_allowed(method text) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO city_hours_probe VALUES (9000000000000,method);
 RETURN true;
EXCEPTION WHEN serialization_failure THEN RETURN false;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
DO $$
DECLARE owner uuid := '00000000-0000-4000-8000-000000000338'; result bigint;
BEGIN
 IF NOT pg_temp.city_hours_allowed('delivery') THEN RAISE EXCEPTION 'Unscheduled store blocked'; END IF;
 INSERT INTO geography.city_operating_hours(city_id,schedule_enabled) VALUES (9000000000000,true);
 IF pg_temp.city_hours_allowed('pickup') THEN RAISE EXCEPTION 'Unbound city admitted'; END IF;
 result:=merchants.set_store_availability_with_city('00000000-0000-4000-8000-000000000339',
  9000000000000,1,true,'',true,true,NULL,NULL,NULL,NULL,NULL,NULL,9000000000000,'all_orders');
 IF result<>-2 THEN RAISE EXCEPTION 'Foreign owner admitted: %',result; END IF;
 result:=merchants.set_store_availability_with_city(owner,9000000000000,1,true,'',true,true,
  NULL,NULL,NULL,NULL,NULL,NULL,9000000000000,'delivery_only');
 IF result<>2 THEN RAISE EXCEPTION 'City selection failed: %',result; END IF;
 IF pg_temp.city_hours_allowed('delivery') OR NOT pg_temp.city_hours_allowed('pickup') THEN
  RAISE EXCEPTION 'Delivery-only policy failed';
 END IF;
 result:=merchants.set_store_availability_with_city(owner,9000000000000,2,true,'',true,true,
  NULL,NULL,NULL,NULL,NULL,NULL,9000000000000,'all_orders');
 IF result<>3 OR pg_temp.city_hours_allowed('pickup') OR pg_temp.city_hours_allowed('delivery') THEN
  RAISE EXCEPTION 'All-orders policy failed';
 END IF;
 result:=merchants.set_store_availability_with_city(owner,9000000000000,2,true,'',true,true,
  NULL,NULL,NULL,NULL,NULL,NULL,9000000000000,'delivery_only');
 IF result<>-1 THEN RAISE EXCEPTION 'Stale policy accepted'; END IF;
 UPDATE geography.city_operating_hours SET schedule_enabled=false WHERE city_id=9000000000000;
 IF NOT pg_temp.city_hours_allowed('pickup') OR NOT pg_temp.city_hours_allowed('delivery') THEN
  RAISE EXCEPTION 'Reopened city blocked';
 END IF;
 IF NOT EXISTS(SELECT FROM pg_trigger WHERE tgrelid='commerce.orders'::regclass
  AND tgname='enforce_store_city_hours' AND tgenabled='O') THEN RAISE EXCEPTION 'Order guard missing'; END IF;
END;
$$;
-- +goose StatementEnd
ROLLBACK;
