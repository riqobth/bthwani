-- +goose Up
ALTER TABLE geography.customer_addresses
  ADD COLUMN latitude double precision,
  ADD COLUMN longitude double precision,
  ADD CONSTRAINT customer_address_pin_pair CHECK (
    (latitude IS NULL AND longitude IS NULL) OR
    (latitude IS NOT NULL AND longitude IS NOT NULL AND latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180)
  );
-- +goose StatementBegin
CREATE FUNCTION geography.clear_changed_address_pin() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
  IF NEW.address IS DISTINCT FROM OLD.address OR NEW.service_area_id IS DISTINCT FROM OLD.service_area_id THEN
    NEW.latitude:=NULL;
    NEW.longitude:=NULL;
  END IF;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER clear_changed_address_pin BEFORE UPDATE OF address,service_area_id ON geography.customer_addresses
FOR EACH ROW EXECUTE FUNCTION geography.clear_changed_address_pin();
REVOKE ALL ON FUNCTION geography.clear_changed_address_pin() FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION geography.create_customer_address_with_pin(
 subject uuid, label text, area bigint, address_text text, recipient text, is_default boolean,
 lat double precision, lon double precision)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result bigint;
BEGIN
 IF (lat IS NULL)<>(lon IS NULL) OR (lat IS NOT NULL AND NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180)) THEN RETURN -2; END IF;
 result:=geography.create_customer_address(subject,label,area,address_text,recipient,is_default);
 IF result>0 AND lat IS NOT NULL THEN
   UPDATE geography.customer_addresses SET latitude=lat,longitude=lon WHERE id=result;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION geography.update_customer_address_with_pin(
 subject uuid,target bigint,expected bigint,label text,area bigint,address_text text,recipient text,is_default boolean,
 pin_provided boolean,lat double precision,lon double precision)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result bigint;
BEGIN
 IF pin_provided IS NULL OR (lat IS NULL)<>(lon IS NULL) OR
   (lat IS NOT NULL AND NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180)) THEN RETURN -2; END IF;
 result:=geography.update_customer_address(subject,target,expected,label,area,address_text,recipient,is_default);
 IF result>0 AND pin_provided THEN
   UPDATE geography.customer_addresses SET latitude=lat,longitude=lon WHERE id=target;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.create_customer_address_with_pin(uuid,text,bigint,text,text,boolean,double precision,double precision),
 geography.update_customer_address_with_pin(uuid,bigint,bigint,text,bigint,text,text,boolean,boolean,double precision,double precision) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION geography.create_customer_address_with_pin(uuid,text,bigint,text,text,boolean,double precision,double precision),
 geography.update_customer_address_with_pin(uuid,bigint,bigint,text,bigint,text,text,boolean,boolean,double precision,double precision) TO scope_runtime;
CREATE OR REPLACE VIEW geography.customer_saved_addresses AS
    SELECT l.provider_subject,ca.id,ca.label,ca.service_area_id,
           c.id AS city_id,c.country_code,c.name AS city_name,
           sa.name AS service_area_name,(sa.active AND c.active) AS service_area_active,
           ca.address,ca.recipient_name,ca.is_default,ca.revision,ca.latitude,ca.longitude
    FROM geography.customer_addresses ca
    JOIN identity.identity_links l ON l.person_id=ca.person_id
    JOIN geography.service_areas sa ON sa.id=ca.service_area_id
    JOIN geography.cities c ON c.id=sa.city_id;
-- +goose Down
-- Forward recovery preserves saved pins.
