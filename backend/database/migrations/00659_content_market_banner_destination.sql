-- +goose Up
ALTER TABLE content.banners
 DROP CONSTRAINT banners_destination_kind_check,
 DROP CONSTRAINT banners_placement_destination_check,
 ADD CONSTRAINT banners_destination_kind_check CHECK (destination_kind IN ('none','browse','parcels','rides','market','reservations','store','reservation_offer')),
 ADD CONSTRAINT banners_placement_destination_check CHECK (
  (placement='discovery' AND destination_kind IN ('none','browse','parcels','rides','market','reservations','store')) OR
  (placement='discovery_offers' AND destination_kind='store') OR
  (placement='reservations' AND destination_kind IN ('none','reservation_offer')));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.valid_banner_destination(p_placement text, p_destination jsonb) RETURNS boolean
LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
    SELECT CASE
      WHEN jsonb_typeof(p_destination)<>'object' OR jsonb_typeof(p_destination->'kind')<>'string' THEN false
      WHEN p_placement='discovery' AND p_destination->>'kind' IN ('none','browse','parcels','rides','market','reservations')
        THEN p_destination-'kind'='{}'::jsonb
      WHEN p_placement IN ('discovery','discovery_offers') AND p_destination->>'kind'='store'
        THEN p_destination-'kind'-'storeId'='{}'::jsonb
          AND jsonb_typeof(p_destination->'storeId')='number'
          AND (p_destination->>'storeId') ~ '^[1-9][0-9]{0,15}$'
          AND (p_destination->>'storeId')::numeric<=9007199254740991
      WHEN p_placement='reservations' AND p_destination->>'kind'='none'
        THEN p_destination-'kind'='{}'::jsonb
      WHEN p_placement='reservations' AND p_destination->>'kind'='reservation_offer'
        THEN p_destination-'kind'-'storeId'-'offerId'='{}'::jsonb
          AND jsonb_typeof(p_destination->'storeId')='number'
          AND jsonb_typeof(p_destination->'offerId')='number'
          AND (p_destination->>'storeId') ~ '^[1-9][0-9]{0,15}$'
          AND (p_destination->>'offerId') ~ '^[1-9][0-9]{0,15}$'
          AND (p_destination->>'storeId')::numeric<=9007199254740991
          AND (p_destination->>'offerId')::numeric<=9007199254740991
      ELSE false
    END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.valid_banner_destination(p_placement text, p_destination jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION content.valid_banner_destination(p_placement text, p_destination jsonb) TO scope_runtime;

-- +goose Down
-- Preserve existing content. Reassign market destinations before reverting.
-- +goose StatementBegin
DO $$ BEGIN
 IF EXISTS(SELECT FROM content.banners WHERE destination_kind='market') THEN
  RAISE EXCEPTION 'Reassign market banner destinations before reverting';
 END IF;
END $$;
-- +goose StatementEnd
ALTER TABLE content.banners
 DROP CONSTRAINT banners_destination_kind_check,
 DROP CONSTRAINT banners_placement_destination_check,
 ADD CONSTRAINT banners_destination_kind_check CHECK (destination_kind IN ('none','browse','parcels','rides','reservations','store','reservation_offer')),
 ADD CONSTRAINT banners_placement_destination_check CHECK (
  (placement='discovery' AND destination_kind IN ('none','browse','parcels','rides','reservations','store')) OR
  (placement='discovery_offers' AND destination_kind='store') OR
  (placement='reservations' AND destination_kind IN ('none','reservation_offer')));
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.valid_banner_destination(p_placement text, p_destination jsonb) RETURNS boolean
LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
    SELECT CASE
      WHEN jsonb_typeof(p_destination)<>'object' OR jsonb_typeof(p_destination->'kind')<>'string' THEN false
      WHEN p_placement='discovery' AND p_destination->>'kind' IN ('none','browse','parcels','rides','reservations')
        THEN p_destination-'kind'='{}'::jsonb
      WHEN p_placement IN ('discovery','discovery_offers') AND p_destination->>'kind'='store'
        THEN p_destination-'kind'-'storeId'='{}'::jsonb
          AND jsonb_typeof(p_destination->'storeId')='number'
          AND (p_destination->>'storeId') ~ '^[1-9][0-9]{0,15}$'
          AND (p_destination->>'storeId')::numeric<=9007199254740991
      WHEN p_placement='reservations' AND p_destination->>'kind'='none'
        THEN p_destination-'kind'='{}'::jsonb
      WHEN p_placement='reservations' AND p_destination->>'kind'='reservation_offer'
        THEN p_destination-'kind'-'storeId'-'offerId'='{}'::jsonb
          AND jsonb_typeof(p_destination->'storeId')='number'
          AND jsonb_typeof(p_destination->'offerId')='number'
          AND (p_destination->>'storeId') ~ '^[1-9][0-9]{0,15}$'
          AND (p_destination->>'offerId') ~ '^[1-9][0-9]{0,15}$'
          AND (p_destination->>'storeId')::numeric<=9007199254740991
          AND (p_destination->>'offerId')::numeric<=9007199254740991
      ELSE false
    END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.valid_banner_destination(p_placement text, p_destination jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION content.valid_banner_destination(p_placement text, p_destination jsonb) TO scope_runtime;
