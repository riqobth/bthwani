-- +goose Up
-- Read-only eligibility seam for Content-owned reservation banners. The
-- Reservations domain remains authoritative for offers and booking Stores.
-- +goose StatementBegin
CREATE FUNCTION reservations.public_banner_offer_eligible(target_store bigint, target_offer bigint) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
    SELECT EXISTS (
        SELECT FROM reservations.offers o
        JOIN merchants.store_booking_categories a ON a.store_id=o.store_id AND a.category_id=o.category_id
        JOIN merchants.discovery_categories c ON c.id=o.category_id AND c.active AND c.destination='reservations'
        LEFT JOIN merchants.discovery_categories parent ON parent.id=c.parent_id
        WHERE o.store_id=target_store AND o.id=target_offer AND o.state='published'
          AND reservations.store_is_eligible(o.store_id)
          AND (c.parent_id IS NULL OR parent.active)
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION reservations.public_banner_offer_eligible(target_store bigint, target_offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION reservations.public_banner_offer_eligible(target_store bigint, target_offer bigint) TO scope_runtime;

-- +goose Down
DROP FUNCTION reservations.public_banner_offer_eligible(bigint,bigint);
