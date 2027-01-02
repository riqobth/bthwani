-- +goose Up
-- Add remaining structured venue details from Ehjezlee v1.7.0:
--   * rooms_summary, extra_guest_fee_minor, late_checkout_fee_minor, children_policy, location_lat, location_lng
--   * offer_packages.loyalty_points
--   * merchant RPCs for adding/deleting offer packages and updating offer cover images

ALTER TABLE reservations.offers
    ADD COLUMN rooms_summary text NOT NULL DEFAULT '' CHECK (char_length(rooms_summary) <= 160),
    ADD COLUMN extra_guest_fee_minor bigint CHECK (extra_guest_fee_minor IS NULL OR (extra_guest_fee_minor >= 0 AND extra_guest_fee_minor <= 9007199254740991)),
    ADD COLUMN late_checkout_fee_minor bigint CHECK (late_checkout_fee_minor IS NULL OR (late_checkout_fee_minor >= 0 AND late_checkout_fee_minor <= 9007199254740991)),
    ADD COLUMN children_policy text NOT NULL DEFAULT '' CHECK (char_length(children_policy) <= 500),
    ADD COLUMN location_lat double precision CHECK (location_lat IS NULL OR (location_lat >= -90 AND location_lat <= 90)),
    ADD COLUMN location_lng double precision CHECK (location_lng IS NULL OR (location_lng >= -180 AND location_lng <= 180));

ALTER TABLE reservations.offer_packages
    ADD COLUMN loyalty_points numeric(8,2) CHECK (loyalty_points IS NULL OR (loyalty_points >= 0 AND loyalty_points <= 100000));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION reservations.public_offer_detail(target_offer bigint) RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
    SELECT jsonb_build_object(
        'id', o.id,
        'storeId', s.id,
        'storeName', s.name,
        'categoryId', o.category_id,
        'categoryName', c.name_ar,
        'title', o.title,
        'summary', left(o.description, 400),
        'description', o.description,
        'terms', o.terms,
        'mode', o.mode,
        'appointmentDurationMinutes', o.appointment_duration_minutes,
        'priceUnit', o.price_unit,
        'unitPriceMinor', o.unit_price_minor,
        'currency', o.currency,
        'capacity', o.capacity,
        'revision', o.revision::text,
        'city', s.city,
        'coverImageUrl', NULLIF(o.cover_image_url, ''),
        'amenities', o.amenities,
        'roomsSummary', o.rooms_summary,
        'extraGuestFeeMinor', o.extra_guest_fee_minor,
        'lateCheckoutFeeMinor', o.late_checkout_fee_minor,
        'childrenPolicy', o.children_policy,
        'locationLat', o.location_lat,
        'locationLng', o.location_lng,
        'bookingDepositMinor', o.booking_deposit_minor,
        'securityDepositMinor', o.security_deposit_minor,
        'securityDepositNote', o.security_deposit_note,
        'weekendSurchargeMinor', o.weekend_surcharge_minor,
        'packageCount', coalesce((SELECT count(*)::integer FROM reservations.offer_packages p WHERE p.offer_id = o.id AND p.active = true), 0),
        'priceMinMinor', coalesce((SELECT min(p.price_minor) FROM reservations.offer_packages p WHERE p.offer_id = o.id AND p.active = true), o.unit_price_minor),
        'priceMaxMinor', coalesce((SELECT max(p.price_minor) FROM reservations.offer_packages p WHERE p.offer_id = o.id AND p.active = true), o.unit_price_minor),
        'hasDiscount', coalesce((SELECT max(p.discount_percent) FROM reservations.offer_packages p WHERE p.offer_id = o.id AND p.active = true), 0) > 0,
        'maxDiscountPercent', (SELECT max(p.discount_percent) FROM reservations.offer_packages p WHERE p.offer_id = o.id AND p.active = true),
        'packages', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'id', p.id,
                'title', p.title,
                'timeWindow', p.time_window,
                'durationLabel', p.duration_label,
                'priceMinor', p.price_minor,
                'originalPriceMinor', p.original_price_minor,
                'discountPercent', p.discount_percent,
                'maxGuests', p.max_guests,
                'loyaltyPoints', p.loyalty_points
            ) ORDER BY p.sort_order, p.id)
            FROM reservations.offer_packages p
            WHERE p.offer_id = o.id AND p.active = true
        ), '[]'::jsonb)
    )
    FROM reservations.offers o
    JOIN merchants.published_stores s ON s.id = o.store_id
    JOIN merchants.store_booking_categories a ON a.store_id = o.store_id AND a.category_id = o.category_id
    JOIN merchants.discovery_categories c ON c.id = o.category_id AND c.active AND c.destination = 'reservations'
    LEFT JOIN merchants.discovery_categories parent ON parent.id = c.parent_id
    WHERE o.id = target_offer
      AND o.state = 'published'
      AND reservations.store_is_eligible(o.store_id)
      AND (c.parent_id IS NULL OR parent.active);
$function$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION reservations.public_offer_detail(target_offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION reservations.public_offer_detail(target_offer bigint) TO scope_runtime;

-- +goose Down
ALTER TABLE reservations.offer_packages DROP COLUMN IF EXISTS loyalty_points;
ALTER TABLE reservations.offers
    DROP COLUMN IF EXISTS location_lng,
    DROP COLUMN IF EXISTS location_lat,
    DROP COLUMN IF EXISTS children_policy,
    DROP COLUMN IF EXISTS late_checkout_fee_minor,
    DROP COLUMN IF EXISTS extra_guest_fee_minor,
    DROP COLUMN IF EXISTS rooms_summary;
