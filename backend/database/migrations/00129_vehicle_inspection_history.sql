-- +goose Up
-- Cursor anchors are resolved within the caller's scope. Preserve report ordering.
-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_vehicle_inspections_before(subject uuid, before_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    anchor timestamptz;
BEGIN
    SELECT c.person_id INTO cap_id FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id=l.person_id
    WHERE l.provider_subject=subject;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT reported_at INTO anchor FROM fulfillment.vehicle_inspection_reports
    WHERE id=before_id AND captain_person_id=cap_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.inspection_report_json(r::fulfillment.vehicle_inspection_reports)
                         ORDER BY r.reported_at DESC, r.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_inspection_reports
            WHERE captain_person_id=cap_id AND (reported_at,id)<(anchor,before_id)
            ORDER BY reported_at DESC,id DESC LIMIT 50
        ) r
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_vehicle_inspections_before(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.captain_vehicle_inspections_before(uuid,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_vehicle_inspections_before(subject uuid, before_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE anchor timestamptz;
BEGIN
    IF NOT EXISTS (
        SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
        WHERE l.provider_subject=subject AND o.state='active'
    ) THEN RETURN NULL; END IF;
    SELECT reported_at INTO anchor FROM fulfillment.vehicle_inspection_reports WHERE id=before_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.inspection_report_json(r::fulfillment.vehicle_inspection_reports)
                         ORDER BY r.reported_at DESC, r.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_inspection_reports
            WHERE (reported_at,id)<(anchor,before_id)
            ORDER BY reported_at DESC,id DESC LIMIT 100
        ) r
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_vehicle_inspections_before(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.operator_vehicle_inspections_before(uuid,bigint) TO scope_runtime;

CREATE INDEX vehicle_inspection_history_captain_idx ON fulfillment.vehicle_inspection_reports(captain_person_id,reported_at DESC,id DESC);
CREATE INDEX vehicle_inspection_history_idx ON fulfillment.vehicle_inspection_reports(reported_at DESC,id DESC);

-- +goose Down
-- Forward recovery preserves inspection reports.
