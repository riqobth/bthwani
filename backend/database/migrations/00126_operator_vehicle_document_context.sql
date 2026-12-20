-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_vehicle_document_contexts()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'document', fulfillment.vehicle_document_json(d),
        'vehicle', jsonb_build_object(
            'vehicleType', v.vehicle_type,
            'plateNumber', v.plate_number,
            'makeModel', v.make_model,
            'revision', v.revision
        )
    ) ORDER BY (d.verification_state = 'pending') DESC,
               (d.expires_on IS NULL) ASC, d.expires_on ASC,
               d.updated_at DESC, d.captain_person_id ASC, d.doc_type ASC), '[]'::jsonb)
    FROM fulfillment.captain_vehicle_documents d
    JOIN fulfillment.captain_vehicles v USING (captain_person_id);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_vehicle_document_contexts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.operator_vehicle_document_contexts() TO scope_runtime;

-- +goose Down
-- Forward recovery retains the read-only contract.
