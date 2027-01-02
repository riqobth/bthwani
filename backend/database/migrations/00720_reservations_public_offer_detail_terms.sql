-- +goose Up
-- Expose structured Yemeni venue terms (amenities, booking deposit, property security deposit,
-- weekend surcharge) from reservations.public_offer_detail.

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
        'weekendSurchargeMinor', o.weekend_surcharge_minor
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
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION reservations.public_offer_detail(target_offer bigint) RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
    SELECT jsonb_build_object('id',o.id,'storeId',s.id,'storeName',s.name,'categoryId',o.category_id,'categoryName',c.name_ar,
        'title',o.title,'summary',left(o.description,400),'description',o.description,'terms',o.terms,'mode',o.mode,'appointmentDurationMinutes',o.appointment_duration_minutes,
        'priceUnit',o.price_unit,'unitPriceMinor',o.unit_price_minor,'currency',o.currency,'capacity',o.capacity,
        'revision',o.revision::text,'city',s.city)
    FROM reservations.offers o JOIN merchants.published_stores s ON s.id=o.store_id
    JOIN merchants.store_booking_categories a ON a.store_id=o.store_id AND a.category_id=o.category_id
    JOIN merchants.discovery_categories c ON c.id=o.category_id AND c.active AND c.destination='reservations'
    LEFT JOIN merchants.discovery_categories parent ON parent.id=c.parent_id
    WHERE o.id=target_offer AND o.state='published' AND reservations.store_is_eligible(o.store_id)
      AND (c.parent_id IS NULL OR parent.active);
$function$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION reservations.public_offer_detail(target_offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION reservations.public_offer_detail(target_offer bigint) TO scope_runtime;
