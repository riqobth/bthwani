-- +goose Up
-- Update reservations.create_offer to accept YER-SANAA (قديم) / YER-ADEN (جديد)
-- and optional structured venue terms: amenities, bookingDepositMinor,
-- securityDepositMinor, securityDepositNote, weekendSurchargeMinor.

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION reservations.create_offer(subject uuid, target_store bigint, command uuid, body jsonb) RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    replay jsonb;
    person bigint;
    offer reservations.offers%ROWTYPE;
    response jsonb;
    category bigint;
    requested_capacity integer;
    title_value text;
    description_value text;
    terms_value text;
    period_mode text;
    duration_value integer;
    unit_value text;
    price_value bigint;
    currency_value text;
    state_value text;
    amenities_value text[] := '{}'::text[];
    booking_deposit_value bigint;
    security_deposit_value bigint;
    security_note_value text := '';
    weekend_surcharge_value bigint;
BEGIN
    IF command IS NULL OR body IS NULL OR jsonb_typeof(body) <> 'object' OR
       body - ARRAY[
           'requestId','title','description','terms','categoryId','mode',
           'appointmentDurationMinutes','priceUnit','unitPriceMinor','currency','capacity','state',
           'amenities','bookingDepositMinor','securityDepositMinor','securityDepositNote','weekendSurchargeMinor'
       ] <> '{}'::jsonb OR
       body->>'requestId' IS DISTINCT FROM command::text OR
       jsonb_typeof(body->'title') IS DISTINCT FROM 'string' OR
       jsonb_typeof(body->'description') IS DISTINCT FROM 'string' OR
       jsonb_typeof(body->'terms') IS DISTINCT FROM 'string' OR
       jsonb_typeof(body->'categoryId') IS DISTINCT FROM 'number' OR coalesce((body->>'categoryId'),'') !~ '^[0-9]+$' OR
       jsonb_typeof(body->'mode') IS DISTINCT FROM 'string' OR
       jsonb_typeof(body->'priceUnit') IS DISTINCT FROM 'string' OR
       jsonb_typeof(body->'unitPriceMinor') IS DISTINCT FROM 'number' OR coalesce((body->>'unitPriceMinor'),'') !~ '^[0-9]+$' OR
       jsonb_typeof(body->'currency') IS DISTINCT FROM 'string' OR
       jsonb_typeof(body->'capacity') IS DISTINCT FROM 'number' OR coalesce((body->>'capacity'),'') !~ '^[0-9]+$' OR
       jsonb_typeof(body->'state') IS DISTINCT FROM 'string' OR
       NOT body ? 'appointmentDurationMinutes'
    THEN
        RETURN '400'::jsonb;
    END IF;

    title_value := body->>'title';
    description_value := body->>'description';
    terms_value := body->>'terms';
    category := (body->>'categoryId')::bigint;
    period_mode := body->>'mode';
    unit_value := body->>'priceUnit';
    price_value := (body->>'unitPriceMinor')::bigint;
    currency_value := body->>'currency';
    state_value := body->>'state';
    requested_capacity := (body->>'capacity')::integer;

    IF jsonb_typeof(body->'appointmentDurationMinutes') = 'number' THEN
        IF coalesce((body->>'appointmentDurationMinutes'),'') !~ '^[0-9]+$' THEN RETURN '400'::jsonb; END IF;
        duration_value := (body->>'appointmentDurationMinutes')::integer;
    ELSIF body->'appointmentDurationMinutes' IS DISTINCT FROM 'null'::jsonb THEN
        RETURN '400'::jsonb;
    END IF;

    IF body ? 'amenities' AND body->'amenities' IS DISTINCT FROM 'null'::jsonb THEN
        IF jsonb_typeof(body->'amenities') <> 'array' OR jsonb_array_length(body->'amenities') > 30 THEN
            RETURN '400'::jsonb;
        END IF;
        SELECT coalesce(array_agg(btrim(elem)), '{}'::text[]) INTO amenities_value
        FROM jsonb_array_elements_text(body->'amenities') elem
        WHERE btrim(elem) <> '' AND char_length(btrim(elem)) <= 80;
    END IF;

    IF body ? 'bookingDepositMinor' AND body->'bookingDepositMinor' IS DISTINCT FROM 'null'::jsonb THEN
        IF jsonb_typeof(body->'bookingDepositMinor') <> 'number' OR coalesce((body->>'bookingDepositMinor'),'') !~ '^[0-9]+$' THEN RETURN '400'::jsonb; END IF;
        booking_deposit_value := (body->>'bookingDepositMinor')::bigint;
        IF booking_deposit_value < 0 OR booking_deposit_value > 9007199254740991 THEN RETURN '400'::jsonb; END IF;
    END IF;

    IF body ? 'securityDepositMinor' AND body->'securityDepositMinor' IS DISTINCT FROM 'null'::jsonb THEN
        IF jsonb_typeof(body->'securityDepositMinor') <> 'number' OR coalesce((body->>'securityDepositMinor'),'') !~ '^[0-9]+$' THEN RETURN '400'::jsonb; END IF;
        security_deposit_value := (body->>'securityDepositMinor')::bigint;
        IF security_deposit_value < 0 OR security_deposit_value > 9007199254740991 THEN RETURN '400'::jsonb; END IF;
    END IF;

    IF body ? 'securityDepositNote' AND body->'securityDepositNote' IS DISTINCT FROM 'null'::jsonb THEN
        IF jsonb_typeof(body->'securityDepositNote') <> 'string' THEN RETURN '400'::jsonb; END IF;
        security_note_value := btrim(body->>'securityDepositNote');
        IF char_length(security_note_value) > 240 THEN RETURN '400'::jsonb; END IF;
    END IF;

    IF body ? 'weekendSurchargeMinor' AND body->'weekendSurchargeMinor' IS DISTINCT FROM 'null'::jsonb THEN
        IF jsonb_typeof(body->'weekendSurchargeMinor') <> 'number' OR coalesce((body->>'weekendSurchargeMinor'),'') !~ '^[0-9]+$' THEN RETURN '400'::jsonb; END IF;
        weekend_surcharge_value := (body->>'weekendSurchargeMinor')::bigint;
        IF weekend_surcharge_value < 0 OR weekend_surcharge_value > 9007199254740991 THEN RETURN '400'::jsonb; END IF;
    END IF;

    IF char_length(title_value) NOT BETWEEN 1 AND 120 OR title_value <> btrim(title_value) OR
       char_length(description_value) > 5000 OR
       char_length(terms_value) NOT BETWEEN 1 AND 5000 OR terms_value <> btrim(terms_value) OR
       category < 1 OR
       period_mode NOT IN ('date_range','appointment') OR
       unit_value NOT IN ('day','hour','booking') OR
       price_value NOT BETWEEN 0 AND 9007199254740991 OR
       currency_value !~ '^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$' OR
       requested_capacity NOT BETWEEN 1 AND 1000000 OR
       state_value NOT IN ('draft','published','paused') OR
       (period_mode = 'date_range' AND (duration_value IS NOT NULL OR unit_value <> 'day')) OR
       (period_mode = 'appointment' AND (duration_value IS NULL OR duration_value NOT BETWEEN 1 AND 1440 OR unit_value NOT IN ('hour','booking') OR (unit_value = 'hour' AND duration_value % 60 <> 0)))
    THEN
        RETURN '400'::jsonb;
    END IF;

    person := reservations.store_actor(subject, target_store);
    IF person IS NULL THEN RETURN NULL; END IF;

    replay := reservations.command_replay(subject, command, 'create_offer', target_store, body);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    IF NOT reservations.lock_booking_category(target_store, category) THEN RETURN '409'::jsonb; END IF;

    INSERT INTO reservations.offers(
        store_id, category_id, title, description, terms, mode, appointment_duration_minutes,
        price_unit, unit_price_minor, currency, capacity, state,
        amenities, booking_deposit_minor, security_deposit_minor, security_deposit_note, weekend_surcharge_minor
    ) VALUES (
        target_store, category, title_value, description_value, terms_value, period_mode, duration_value,
        unit_value, price_value, currency_value, requested_capacity, state_value,
        amenities_value, booking_deposit_value, security_deposit_value, security_note_value, weekend_surcharge_value
    ) RETURNING * INTO offer;

    response := jsonb_build_object(
        'id', offer.id,
        'storeId', offer.store_id,
        'categoryId', offer.category_id,
        'title', offer.title,
        'description', offer.description,
        'terms', offer.terms,
        'mode', offer.mode,
        'appointmentDurationMinutes', offer.appointment_duration_minutes,
        'priceUnit', offer.price_unit,
        'unitPriceMinor', offer.unit_price_minor,
        'currency', offer.currency,
        'capacity', offer.capacity,
        'state', offer.state,
        'revision', offer.revision::text,
        'availabilityRevision', offer.availability_revision::text,
        'amenities', offer.amenities,
        'bookingDepositMinor', offer.booking_deposit_minor,
        'securityDepositMinor', offer.security_deposit_minor,
        'securityDepositNote', offer.security_deposit_note,
        'weekendSurchargeMinor', offer.weekend_surcharge_minor
    );
    INSERT INTO reservations.command_receipts VALUES (command, subject, 'create_offer', target_store, body, response, clock_timestamp());
    RETURN response;
EXCEPTION WHEN numeric_value_out_of_range OR invalid_text_representation THEN
    RETURN '400'::jsonb;
END;
$function$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION reservations.create_offer(subject uuid, target_store bigint, command uuid, body jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION reservations.create_offer(subject uuid, target_store bigint, command uuid, body jsonb) TO scope_runtime;

-- +goose Down
SELECT 1;
