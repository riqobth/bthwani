-- +goose Up
ALTER TABLE mobility.rides ADD COLUMN rating smallint,
 ADD CONSTRAINT ride_rating_check CHECK (rating IS NULL OR (status='completed' AND rating BETWEEN 1 AND 5));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.ride_json(r mobility.rides)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',r.id,'customerPersonId',r.customer_person_id,
 'captainPersonId',r.captain_person_id,'pickupAreaId',r.pickup_area_id,
 'pickupAddress',r.pickup_address,'pickupAccessNote',r.pickup_access_note,
 'pickupLatitude',r.pickup_latitude,'pickupLongitude',r.pickup_longitude,
 'dropoffAreaId',r.dropoff_area_id,'dropoffAddress',r.dropoff_address,
 'dropoffAccessNote',r.dropoff_access_note,'dropoffLatitude',r.dropoff_latitude,
 'dropoffLongitude',r.dropoff_longitude,'vehicleClass',r.vehicle_class,'status',r.status,
 'fareMinor',r.fare_minor,'fareCurrency',r.fare_currency,
 'fareApproved',r.fare_approved_revision IS NOT NULL,'rating',r.rating,'revision',r.revision,
 'createdAt',r.created_at,'updatedAt',r.updated_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION mobility.rate_customer_ride(subject uuid,target_id bigint,score bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; r mobility.rides;
BEGIN
 IF score IS NULL OR score NOT BETWEEN 1 AND 5 THEN
  RAISE EXCEPTION 'invalid rating' USING ERRCODE='22023';
 END IF;
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF person IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO r FROM mobility.rides WHERE id=target_id AND customer_person_id=person FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF r.status<>'completed' THEN
  RAISE EXCEPTION 'ride not completed' USING ERRCODE='40001';
 END IF;
 IF r.rating IS NOT NULL THEN
  IF r.rating=score THEN RETURN mobility.ride_json(r); END IF;
  RAISE EXCEPTION 'ride already rated' USING ERRCODE='40001';
 END IF;
 UPDATE mobility.rides SET rating=score,revision=revision+1,updated_at=clock_timestamp()
 WHERE id=target_id RETURNING * INTO r;
 RETURN mobility.ride_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.rate_customer_ride(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.rate_customer_ride(uuid,bigint,bigint) TO scope_runtime;

-- +goose Down
-- Preserve recorded ratings during forward recovery.
SELECT 1;
