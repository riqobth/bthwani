-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION logistics.get_parcel_submission(subject uuid, req uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT logistics.parcel_json(p)
    FROM identity.identity_links l
    JOIN logistics.parcel_requests p ON p.customer_person_id = l.person_id
    WHERE l.provider_subject = subject AND p.request_id = req;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.get_parcel_submission(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.get_parcel_submission(uuid, uuid) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves parcel history and client request identities.
