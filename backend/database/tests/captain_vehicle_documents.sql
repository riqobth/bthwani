BEGIN;

DO $$
DECLARE
    cap_person bigint := 92001;
    cap_subject uuid := '92001000-0000-4000-8000-000000000001';
    other_subject uuid := '92002000-0000-4000-8000-000000000002';
    doc jsonb;
    docs jsonb;
BEGIN
    INSERT INTO identity.people(id) VALUES (cap_person);

    INSERT INTO identity.identity_links(provider_subject, person_id)
    VALUES (cap_subject, cap_person);

    INSERT INTO fulfillment.captains(person_id, active)
    VALUES (cap_person, true);

    -- Non-captain gets NULL
    IF fulfillment.list_captain_vehicle_documents(other_subject) IS NOT NULL THEN
        RAISE EXCEPTION 'expected NULL for non-captain document list';
    END IF;

    -- Document before vehicle fails with 22023
    BEGIN
        PERFORM fulfillment.upsert_captain_vehicle_document(cap_subject, 'driver_license', 'LIC-001', '2028-01-01', 0);
        RAISE EXCEPTION 'expected 22023 when vehicle missing';
    EXCEPTION WHEN SQLSTATE '22023' THEN
        NULL;
    END;

    -- Register vehicle
    PERFORM fulfillment.upsert_captain_vehicle(cap_subject, 'motorcycle', '1234-TST', 'Honda 2025', 'Black', 0);

    -- Empty list initially
    docs := fulfillment.list_captain_vehicle_documents(cap_subject);
    IF jsonb_array_length(docs) <> 0 THEN
        RAISE EXCEPTION 'expected empty document list initially, got %', docs;
    END IF;

    -- Insert driver_license
    doc := fulfillment.upsert_captain_vehicle_document(cap_subject, 'driver_license', 'LIC-001', '2028-01-01', 0);
    IF doc->>'docType' <> 'driver_license' OR doc->>'verificationState' <> 'pending' OR (doc->>'revision')::bigint <> 1 THEN
        RAISE EXCEPTION 'unexpected inserted doc: %', doc;
    END IF;

    -- Stale revision raises 40001
    BEGIN
        PERFORM fulfillment.upsert_captain_vehicle_document(cap_subject, 'driver_license', 'LIC-002', '2029-01-01', 0);
        RAISE EXCEPTION 'expected 40001 on stale revision';
    EXCEPTION WHEN SQLSTATE '40001' THEN
        NULL;
    END;

    -- Reject without note raises 22023
    BEGIN
        PERFORM fulfillment.operator_review_vehicle_document(cap_person, 'driver_license', 1, 'rejected', '   ');
        RAISE EXCEPTION 'expected 22023 on empty reject note';
    EXCEPTION WHEN SQLSTATE '22023' THEN
        NULL;
    END;

    -- Operator rejects with note
    doc := fulfillment.operator_review_vehicle_document(cap_person, 'driver_license', 1, 'rejected', 'Unclear expiry date');
    IF doc->>'verificationState' <> 'rejected' OR doc->>'reviewNote' <> 'Unclear expiry date' OR (doc->>'revision')::bigint <> 2 THEN
        RAISE EXCEPTION 'unexpected rejected doc: %', doc;
    END IF;

    -- Captain updates -> resets to pending and clears note
    doc := fulfillment.upsert_captain_vehicle_document(cap_subject, 'driver_license', 'LIC-001-R', '2029-06-30', 2);
    IF doc->>'verificationState' <> 'pending' OR doc->>'reviewNote' <> '' OR (doc->>'revision')::bigint <> 3 THEN
        RAISE EXCEPTION 'unexpected reset doc: %', doc;
    END IF;

    -- Operator verifies
    doc := fulfillment.operator_review_vehicle_document(cap_person, 'driver_license', 3, 'verified', 'Checked');
    IF doc->>'verificationState' <> 'verified' OR (doc->>'revision')::bigint <> 4 THEN
        RAISE EXCEPTION 'unexpected verified doc: %', doc;
    END IF;

    -- Operator list includes the doc
    docs := fulfillment.operator_list_vehicle_documents();
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(docs) elem WHERE (elem->>'captainPersonId')::bigint = cap_person AND elem->>'docType' = 'driver_license') THEN
        RAISE EXCEPTION 'operator list missing test doc: %', docs;
    END IF;
END;
$$;

ROLLBACK;
