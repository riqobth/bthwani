-- All changes are rolled back after verification.
BEGIN;
SET session_replication_role = replica;
INSERT INTO commerce.orders(
    id, request_id, customer_person_id, store_id, status, currency, total_minor, created_at,
    handover_method, delivery_service_area_id, delivery_city_name, delivery_service_area_name,
    delivery_address, recipient_name
) OVERRIDING SYSTEM VALUE VALUES
    -- Yesterday 09:00 Asia/Aden (morning)
    (909001, '00000000-0000-4000-8000-000000909001', 900102, 902002, 'completed', 'YER', 500, ((date_trunc('day', timezone('Asia/Aden', statement_timestamp())) - interval '1 day' + interval '9 hours') AT TIME ZONE 'Asia/Aden'), 'delivery', 9091, 'Sanaa', 'Sabeen', 'Private Addr 1', 'Private Name 1'),
    (909002, '00000000-0000-4000-8000-000000909002', 900102, 902002, 'accepted',  'YER', 300, ((date_trunc('day', timezone('Asia/Aden', statement_timestamp())) - interval '1 day' + interval '9 hours 30 minutes') AT TIME ZONE 'Asia/Aden'), 'delivery', 9091, 'Sanaa', 'Sabeen', 'Private Addr 2', 'Private Name 2'),
    -- Yesterday 19:00 Asia/Aden (evening)
    (909003, '00000000-0000-4000-8000-000000909003', 900102, 902002, 'completed', 'YER', 400, ((date_trunc('day', timezone('Asia/Aden', statement_timestamp())) - interval '1 day' + interval '19 hours') AT TIME ZONE 'Asia/Aden'), 'delivery', 9092, 'Aden', 'Crater', 'Private Addr 3', 'Private Name 3'),
    -- Cancelled delivery order must be excluded from heatmap
    (909004, '00000000-0000-4000-8000-000000909004', 900102, 902002, 'cancelled', 'YER', 200, ((date_trunc('day', timezone('Asia/Aden', statement_timestamp())) - interval '1 day' + interval '9 hours 15 minutes') AT TIME ZONE 'Asia/Aden'), 'delivery', 9091, 'Sanaa', 'Sabeen', 'Private Addr 4', 'Private Name 4');
-- Pickup order (no delivery_service_area_id) must be excluded from heatmap
INSERT INTO commerce.orders(
    id, request_id, customer_person_id, store_id, status, currency, total_minor, created_at
) OVERRIDING SYSTEM VALUE VALUES
    (909005, '00000000-0000-4000-8000-000000909005', 900102, 902002, 'completed', 'YER', 100, ((date_trunc('day', timezone('Asia/Aden', statement_timestamp())) - interval '1 day' + interval '9 hours 20 minutes') AT TIME ZONE 'Asia/Aden'));
SET session_replication_role = origin;

DO $test$
DECLARE
    res jsonb;
    hm jsonb;
    sabeen jsonb;
    crater jsonb;
BEGIN
    res := commerce.operator_platform_analytics(7);
    hm := res->'demandHeatmap';
    IF jsonb_typeof(hm) IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'Missing demandHeatmap array: %', res;
    END IF;
    SELECT elem INTO sabeen FROM jsonb_array_elements(hm) elem
     WHERE (elem->>'serviceAreaId')::bigint = 9091 AND elem->>'timeSlot' = 'morning';
    SELECT elem INTO crater FROM jsonb_array_elements(hm) elem
     WHERE (elem->>'serviceAreaId')::bigint = 9092 AND elem->>'timeSlot' = 'evening';
    IF sabeen IS NULL OR (sabeen->>'orderCount')::bigint <> 2 OR (sabeen->>'completedOrders')::bigint <> 1 THEN
        RAISE EXCEPTION 'Unexpected Sabeen morning bucket: % (all=%)', sabeen, hm;
    END IF;
    IF crater IS NULL OR (crater->>'orderCount')::bigint <> 1 OR (crater->>'completedOrders')::bigint <> 1 THEN
        RAISE EXCEPTION 'Unexpected Crater evening bucket: % (all=%)', crater, hm;
    END IF;
    IF hm::text LIKE '%Private Addr%' OR hm::text LIKE '%Private Name%' THEN
        RAISE EXCEPTION 'Customer PII leaked into demandHeatmap: %', hm;
    END IF;
END;
$test$;
ROLLBACK;
