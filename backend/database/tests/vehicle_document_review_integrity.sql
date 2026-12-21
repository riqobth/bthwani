\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
    subject uuid := '92501000-0000-4000-8000-000000000001';
    doc jsonb;
    v jsonb;
BEGIN
    -- The verifier seeds this record before migration.
    ASSERT EXISTS (
        SELECT 1 FROM fulfillment.vehicle_document_review_history
        WHERE captain_person_id = 92501 AND doc_type = 'insurance'
          AND previous_state = 'verified' AND reason = 'unbound_review'
    );
    doc := fulfillment.list_captain_vehicle_documents(subject);
    ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(doc) d
        WHERE d->>'docType' = 'insurance' AND d->>'verificationState' = 'pending'
          AND (d->>'revision')::bigint = 3);
    ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(doc) d
        WHERE d->>'docType' = 'driver_license' AND d->>'verificationState' = 'verified');
    -- Cosmetic edits preserve the vehicle-specific review revision.
    v := fulfillment.upsert_captain_vehicle(subject, 'car', 'A-1', 'Toyota', 'Blue', 1);
    ASSERT (v->>'revision')::bigint = 2;
    doc := fulfillment.operator_review_vehicle_document(92501, 'insurance', 3, 'verified', 'checked');
    ASSERT (doc->>'revision')::bigint = 4;
    v := fulfillment.upsert_captain_vehicle(subject, 'car', 'B-2', 'Toyota', 'Blue', 2);
    doc := fulfillment.list_captain_vehicle_documents(subject);
    ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(doc) d
        WHERE d->>'docType' = 'insurance' AND d->>'verificationState' = 'pending'
          AND d->>'reviewNote' = '' AND (d->>'revision')::bigint = 5);
    ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(doc) d
        WHERE d->>'docType' = 'driver_license' AND d->>'verificationState' = 'verified');
    ASSERT EXISTS (SELECT 1 FROM fulfillment.vehicle_document_review_history
        WHERE captain_person_id = 92501 AND doc_type = 'insurance'
          AND previous_state = 'verified' AND previous_note = 'checked'
          AND previous_revision = 4 AND reason = 'vehicle_changed');
    BEGIN
        PERFORM fulfillment.operator_review_vehicle_document(92501, 'insurance', 4, 'verified', '');
        RAISE EXCEPTION 'stale review accepted';
    EXCEPTION WHEN serialization_failure THEN NULL;
    END;
    BEGIN
        PERFORM fulfillment.upsert_captain_vehicle_document(subject, 'insurance', 'NEW', NULL, 4);
        RAISE EXCEPTION 'stale document accepted';
    EXCEPTION WHEN serialization_failure THEN NULL;
    END;
    BEGIN
        PERFORM fulfillment.operator_review_vehicle_document(92501, 'insurance', NULL, 'verified', '');
        RAISE EXCEPTION 'null revision accepted';
    EXCEPTION WHEN serialization_failure THEN NULL;
    END;
    ASSERT NOT has_table_privilege('scope_runtime', 'fulfillment.vehicle_document_review_history', 'SELECT');
    ASSERT NOT has_table_privilege('scope_runtime', 'fulfillment.vehicle_document_review_history', 'INSERT');
    ASSERT NOT has_function_privilege('scope_runtime', 'fulfillment.invalidate_vehicle_document_reviews()', 'EXECUTE');
END;
$$;
ROLLBACK;
