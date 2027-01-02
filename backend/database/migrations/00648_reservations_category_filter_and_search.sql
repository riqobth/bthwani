-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION reservations.public_offer_page(after_id bigint,filter_category bigint,filter_city text,filter_mode text,filter_currency text,filter_query text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE selected merchants.discovery_categories%ROWTYPE; needle text;
BEGIN
    IF after_id IS NULL OR after_id<0 OR after_id>9007199254740991 OR
       filter_category IS NOT NULL AND filter_category NOT BETWEEN 1 AND 9007199254740991 OR
       filter_city IS NOT NULL AND char_length(btrim(filter_city)) NOT BETWEEN 1 AND 100 OR
       filter_mode IS NOT NULL AND filter_mode NOT IN ('date_range','appointment') OR
       filter_currency IS NOT NULL AND filter_currency !~ '^[A-Z]{3}$' OR
       filter_query IS NOT NULL AND char_length(btrim(filter_query)) NOT BETWEEN 1 AND 100 THEN RETURN '400'::jsonb; END IF;
    IF filter_category IS NOT NULL THEN
      SELECT * INTO selected FROM merchants.discovery_categories WHERE id=filter_category AND destination='reservations' AND active;
      IF NOT FOUND OR selected.parent_id IS NOT NULL AND NOT EXISTS(SELECT FROM merchants.discovery_categories p WHERE p.id=selected.parent_id AND p.active) THEN RETURN '[]'::jsonb; END IF;
    END IF;
    needle:=NULLIF(lower(btrim(filter_query)),'');
    RETURN coalesce((SELECT jsonb_agg(item ORDER BY (item->>'id')::bigint) FROM (
        SELECT jsonb_build_object('id',o.id,'storeId',s.id,'storeName',s.name,'categoryId',o.category_id,'categoryName',c.name_ar,
            'title',o.title,'summary',left(o.description,400),'mode',o.mode,'appointmentDurationMinutes',o.appointment_duration_minutes,
            'priceUnit',o.price_unit,'unitPriceMinor',o.unit_price_minor,'currency',o.currency,'capacity',o.capacity,
            'revision',o.revision::text,'city',s.city) AS item
        FROM reservations.offers o JOIN merchants.published_stores s ON s.id=o.store_id
        JOIN merchants.store_booking_categories a ON a.store_id=o.store_id AND a.category_id=o.category_id
        JOIN merchants.discovery_categories c ON c.id=o.category_id AND c.active AND c.destination='reservations'
        LEFT JOIN merchants.discovery_categories parent ON parent.id=c.parent_id
        WHERE o.state='published' AND o.id>after_id AND reservations.store_is_eligible(o.store_id)
          AND (c.parent_id IS NULL OR parent.active)
          AND (selected.id IS NULL OR o.category_id=selected.id OR (selected.parent_id IS NULL AND c.parent_id=selected.id))
          AND (filter_city IS NULL OR lower(s.city)=lower(btrim(filter_city)))
          AND (filter_mode IS NULL OR o.mode=filter_mode) AND (filter_currency IS NULL OR o.currency=filter_currency)
          AND (needle IS NULL OR lower(o.title||' '||o.description||' '||s.name||' '||s.city) LIKE '%'||needle||'%')
        ORDER BY o.id LIMIT 25) page),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION reservations.public_offer_page(after_id bigint,filter_category bigint,filter_city text,filter_mode text,filter_currency text,filter_query text) FROM PUBLIC;
GRANT ALL ON FUNCTION reservations.public_offer_page(after_id bigint,filter_category bigint,filter_city text,filter_mode text,filter_currency text,filter_query text) TO scope_runtime;
DROP FUNCTION reservations.public_offer_page(bigint,bigint,text,text,text);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION reservations.store_is_eligible(target_store bigint) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
    SELECT EXISTS (SELECT FROM merchants.published_stores s
        JOIN merchants.store_booking_categories a ON a.store_id=s.id
        JOIN merchants.discovery_categories c ON c.id=a.category_id
        LEFT JOIN merchants.discovery_categories parent ON parent.id=c.parent_id
        WHERE s.id=target_store AND c.active AND c.destination='reservations'
          AND (c.parent_id IS NULL OR parent.active)
          AND NOT EXISTS(SELECT FROM merchants.store_suspension_decisions d
             WHERE d.store_id=s.id AND d.state='suspended'
               AND d.revision=(SELECT max(x.revision) FROM merchants.store_suspension_decisions x WHERE x.store_id=s.id)));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION reservations.store_is_eligible(target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION reservations.store_is_eligible(target_store bigint) TO scope_runtime;

-- Serialize booking writes with parent-category deactivation at Merchants.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION reservations.lock_booking_category(target_store bigint,category bigint) RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE category_parent_id bigint;
BEGIN
    PERFORM merchants.lock_store_suspension(target_store,true);
    PERFORM 1 FROM merchants.store_drafts WHERE store_id=target_store AND stage='published' FOR SHARE;
    IF NOT FOUND THEN RETURN false; END IF;
    PERFORM 1 FROM merchants.store_reservation_categories WHERE store_id=target_store FOR SHARE;
    SELECT c.parent_id INTO category_parent_id FROM merchants.discovery_categories c
      WHERE c.id=category AND c.destination='reservations' AND c.active FOR SHARE;
    IF NOT FOUND THEN RETURN false; END IF;
    IF category_parent_id IS NOT NULL THEN
      PERFORM 1 FROM merchants.discovery_categories p WHERE p.id=category_parent_id AND p.active FOR SHARE;
      IF NOT FOUND THEN RETURN false; END IF;
    END IF;
    RETURN reservations.store_is_eligible(target_store) AND EXISTS(
        SELECT FROM merchants.store_booking_categories WHERE store_id=target_store AND category_id=category);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION reservations.lock_booking_category(target_store bigint,category bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION reservations.public_offer_detail(target_offer bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION reservations.public_offer_detail(target_offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION reservations.public_offer_detail(target_offer bigint) TO scope_runtime;
