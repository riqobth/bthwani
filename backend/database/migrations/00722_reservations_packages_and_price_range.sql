-- +goose Up
-- Reservation Packages (باقات/فترات متعددة لكل عرض) + computed price range (من – إلى)
-- and discount badges for public_offer_page & public_offer_detail.

CREATE TABLE reservations.offer_packages (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    offer_id bigint NOT NULL REFERENCES reservations.offers(id) ON DELETE CASCADE,
    title text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 2 AND 120),
    time_window text NOT NULL DEFAULT '' CHECK (char_length(time_window) <= 120),
    duration_label text NOT NULL DEFAULT '' CHECK (char_length(duration_label) <= 80),
    price_minor bigint NOT NULL CHECK (price_minor >= 0 AND price_minor <= 9007199254740991),
    original_price_minor bigint CHECK (original_price_minor IS NULL OR (original_price_minor >= price_minor AND original_price_minor <= 9007199254740991)),
    discount_percent integer CHECK (discount_percent IS NULL OR (discount_percent BETWEEN 1 AND 95)),
    max_guests integer CHECK (max_guests IS NULL OR (max_guests BETWEEN 1 AND 10000)),
    sort_order integer NOT NULL DEFAULT 100 CHECK (sort_order BETWEEN 0 AND 10000),
    active boolean NOT NULL DEFAULT true,
    created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX offer_packages_offer_idx ON reservations.offer_packages (offer_id, sort_order, id) WHERE active = true;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION reservations.public_offer_page(after_id bigint, filter_category bigint, filter_city text, filter_mode text, filter_currency text, filter_query text) RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    selected merchants.discovery_categories%ROWTYPE;
    needle text;
BEGIN
    IF after_id IS NULL OR after_id < 0 OR after_id > 9007199254740991 OR
       (filter_category IS NOT NULL AND filter_category NOT BETWEEN 1 AND 9007199254740991) OR
       (filter_city IS NOT NULL AND char_length(btrim(filter_city)) NOT BETWEEN 1 AND 100) OR
       (filter_mode IS NOT NULL AND filter_mode NOT IN ('date_range','appointment')) OR
       (filter_currency IS NOT NULL AND filter_currency !~ '^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$') OR
       (filter_query IS NOT NULL AND char_length(btrim(filter_query)) NOT BETWEEN 1 AND 100)
    THEN
        RETURN '400'::jsonb;
    END IF;
    IF filter_category IS NOT NULL THEN
        SELECT * INTO selected FROM merchants.discovery_categories WHERE id = filter_category AND destination = 'reservations' AND active;
        IF NOT FOUND OR (selected.parent_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM merchants.discovery_categories p WHERE p.id = selected.parent_id AND p.active)) THEN
            RETURN '[]'::jsonb;
        END IF;
    END IF;
    needle := NULLIF(lower(btrim(filter_query)), '');
    RETURN coalesce((
        SELECT jsonb_agg(item ORDER BY (item->>'id')::bigint)
        FROM (
            SELECT jsonb_build_object(
                'id', o.id,
                'storeId', s.id,
                'storeName', s.name,
                'categoryId', o.category_id,
                'categoryName', c.name_ar,
                'title', o.title,
                'summary', left(o.description, 400),
                'mode', o.mode,
                'appointmentDurationMinutes', o.appointment_duration_minutes,
                'priceUnit', o.price_unit,
                'unitPriceMinor', o.unit_price_minor,
                'currency', o.currency,
                'capacity', o.capacity,
                'revision', o.revision::text,
                'city', s.city,
                'amenities', o.amenities,
                'packageCount', coalesce(pkg.cnt, 0),
                'priceMinMinor', coalesce(pkg.min_price, o.unit_price_minor),
                'priceMaxMinor', coalesce(pkg.max_price, o.unit_price_minor),
                'hasDiscount', coalesce(pkg.max_discount, 0) > 0,
                'maxDiscountPercent', pkg.max_discount
            ) AS item
            FROM reservations.offers o
            JOIN merchants.published_stores s ON s.id = o.store_id
            JOIN merchants.store_booking_categories a ON a.store_id = o.store_id AND a.category_id = o.category_id
            JOIN merchants.discovery_categories c ON c.id = o.category_id AND c.active AND c.destination = 'reservations'
            LEFT JOIN merchants.discovery_categories parent ON parent.id = c.parent_id
            LEFT JOIN LATERAL (
                SELECT
                    count(*)::integer AS cnt,
                    min(p.price_minor) AS min_price,
                    max(p.price_minor) AS max_price,
                    max(p.discount_percent) AS max_discount
                FROM reservations.offer_packages p
                WHERE p.offer_id = o.id AND p.active = true
            ) pkg ON true
            WHERE o.state = 'published'
              AND o.id > after_id
              AND reservations.store_is_eligible(o.store_id)
              AND (c.parent_id IS NULL OR parent.active)
              AND (selected.id IS NULL OR o.category_id = selected.id OR (selected.parent_id IS NULL AND c.parent_id = selected.id))
              AND (filter_city IS NULL OR lower(s.city) = lower(btrim(filter_city)))
              AND (filter_mode IS NULL OR o.mode = filter_mode)
              AND (filter_currency IS NULL OR o.currency = filter_currency)
              AND (needle IS NULL OR lower(o.title || ' ' || o.description || ' ' || s.name || ' ' || s.city) LIKE '%' || needle || '%')
            ORDER BY o.id
            LIMIT 25
        ) page
    ), '[]'::jsonb);
END;
$function$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION reservations.public_offer_page(after_id bigint, filter_category bigint, filter_city text, filter_mode text, filter_currency text, filter_query text) FROM PUBLIC;
GRANT ALL ON FUNCTION reservations.public_offer_page(after_id bigint, filter_category bigint, filter_city text, filter_mode text, filter_currency text, filter_query text) TO scope_runtime;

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
        'amenities', o.amenities,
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
                'maxGuests', p.max_guests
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
DROP TABLE IF EXISTS reservations.offer_packages;
