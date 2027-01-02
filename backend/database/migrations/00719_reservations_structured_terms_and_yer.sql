-- +goose Up
-- Extend reservations currency checks for YER-SANAA (قديم) and YER-ADEN (جديد),
-- and add structured Yemeni venue fields identified in the Ehjezlee v1.7.0 audit:
--   * amenities[]              (وسائل الراحة)
--   * booking_deposit_minor    (العربون)
--   * security_deposit_minor   (التأمين على الممتلكات)
--   * security_deposit_note    (ملاحظة الضمان العيني عند الوصول، مثل خاتم ذهب)
--   * weekend_surcharge_minor  (زيادة الخميس والجمعة)

ALTER TABLE reservations.offers DROP CONSTRAINT offers_currency_check;
ALTER TABLE reservations.offers ADD CONSTRAINT offers_currency_check
    CHECK (currency ~ '^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$');

ALTER TABLE reservations.reservations DROP CONSTRAINT reservations_currency_check;
ALTER TABLE reservations.reservations ADD CONSTRAINT reservations_currency_check
    CHECK (currency ~ '^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$');

ALTER TABLE reservations.offers
    ADD COLUMN amenities text[] NOT NULL DEFAULT '{}'::text[]
        CHECK (cardinality(amenities) <= 30),
    ADD COLUMN booking_deposit_minor bigint
        CHECK (booking_deposit_minor IS NULL OR (booking_deposit_minor >= 0 AND booking_deposit_minor <= 9007199254740991)),
    ADD COLUMN security_deposit_minor bigint
        CHECK (security_deposit_minor IS NULL OR (security_deposit_minor >= 0 AND security_deposit_minor <= 9007199254740991)),
    ADD COLUMN security_deposit_note text NOT NULL DEFAULT ''
        CHECK (char_length(security_deposit_note) <= 240 AND security_deposit_note = btrim(security_deposit_note)),
    ADD COLUMN weekend_surcharge_minor bigint
        CHECK (weekend_surcharge_minor IS NULL OR (weekend_surcharge_minor >= 0 AND weekend_surcharge_minor <= 9007199254740991));

-- +goose Down
ALTER TABLE reservations.offers
    DROP COLUMN IF EXISTS weekend_surcharge_minor,
    DROP COLUMN IF EXISTS security_deposit_note,
    DROP COLUMN IF EXISTS security_deposit_minor,
    DROP COLUMN IF EXISTS booking_deposit_minor,
    DROP COLUMN IF EXISTS amenities;

ALTER TABLE reservations.reservations DROP CONSTRAINT reservations_currency_check;
ALTER TABLE reservations.reservations ADD CONSTRAINT reservations_currency_check
    CHECK (currency ~ '^[A-Z]{3}$');

ALTER TABLE reservations.offers DROP CONSTRAINT offers_currency_check;
ALTER TABLE reservations.offers ADD CONSTRAINT offers_currency_check
    CHECK (currency ~ '^[A-Z]{3}$');
