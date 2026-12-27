-- +goose Up
CREATE TABLE fulfillment.arrival_challenges (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    challenge_id uuid NOT NULL,
    expires_at timestamp with time zone NOT NULL
);

ALTER TABLE fulfillment.assignment_documents ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.assignment_documents_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE fulfillment.captains (
    person_id bigint NOT NULL,
    active boolean NOT NULL,
    available_until timestamp with time zone,
    availability_revision bigint DEFAULT 1 NOT NULL,
    last_minutes integer,
    application_pending boolean DEFAULT false NOT NULL,
    location_revoked_at timestamp with time zone,
    CONSTRAINT captain_pending_not_active CHECK ((NOT (active AND application_pending))),
    CONSTRAINT captains_availability_revision_check CHECK ((availability_revision > 0)),
    CONSTRAINT captains_last_minutes_check CHECK (((last_minutes >= 0) AND (last_minutes <= 1440))),
    CONSTRAINT finite_availability CHECK (isfinite(available_until))
);

CREATE VIEW fulfillment.captain_availability AS
 SELECT l.provider_subject,
    c.availability_revision,
    (GREATEST((0)::numeric, ceil(EXTRACT(epoch FROM (c.available_until - statement_timestamp())))))::bigint AS remaining_seconds
   FROM (fulfillment.captains c
     JOIN identity.identity_links l ON ((l.person_id = c.person_id)))
  WHERE c.active;

CREATE TABLE fulfillment.memberships (
    person_id bigint NOT NULL,
    store_id bigint NOT NULL,
    active boolean NOT NULL
);

CREATE VIEW fulfillment.captain_tasks AS
 SELECT l.provider_subject,
    o.id AS order_id,
    o.store_id,
    d.stage,
    o.revision
   FROM ((((((fulfillment.deliveries d
     JOIN commerce.orders o ON ((o.id = d.order_id)))
     JOIN merchants.store_owners so ON ((so.store_id = o.store_id)))
     JOIN merchants.merchants m ON ((m.id = so.merchant_id)))
     JOIN fulfillment.captains c ON (c.active))
     LEFT JOIN fulfillment.memberships ms ON (((ms.person_id = c.person_id) AND (ms.store_id = o.store_id) AND ms.active)))
     JOIN identity.identity_links l ON ((l.person_id = c.person_id)))
  WHERE ((o.status = 'ready'::text) AND ((c.person_id <> o.customer_person_id) AND (c.person_id <> m.person_id)) AND ((o.delivery_source = 'bthwani'::text) OR (ms.person_id IS NOT NULL) OR ((d.stage = 'picked_up'::text) AND (d.captain_id = c.person_id))) AND ((d.captain_id = c.person_id) OR ((d.stage = 'offered'::text) AND (m.state = 'active'::text) AND (d.offer_expires_at > statement_timestamp()) AND (c.available_until > statement_timestamp()) AND ((d.target_captain_id IS NULL) OR (d.target_captain_id = c.person_id)) AND (NOT (EXISTS ( SELECT 1
           FROM fulfillment.vehicle_safety_holds h
          WHERE ((h.captain_person_id = c.person_id) AND (h.released_at IS NULL))))))));

CREATE TABLE fulfillment.pickup_locations (
    order_id bigint NOT NULL,
    store_name text NOT NULL,
    city text NOT NULL,
    address text NOT NULL,
    CONSTRAINT pickup_locations_address_check CHECK (((char_length(address) >= 1) AND (char_length(address) <= 240))),
    CONSTRAINT pickup_locations_city_check CHECK (((char_length(city) >= 1) AND (char_length(city) <= 100))),
    CONSTRAINT pickup_locations_store_name_check CHECK (((char_length(store_name) >= 1) AND (char_length(store_name) <= 100)))
);

CREATE VIEW fulfillment.captain_board AS
 SELECT t.provider_subject,
    t.order_id,
    t.store_id,
    t.stage,
    t.revision,
    COALESCE(d.handoff_code, ''::text) AS handoff_code,
    (COALESCE(ceil(EXTRACT(epoch FROM (d.offer_expires_at - statement_timestamp()))), (0)::numeric))::integer AS offer_seconds,
    o.delivery_service_area_id,
    o.delivery_city_name,
    o.delivery_service_area_name,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text]))) THEN o.delivery_address
            ELSE NULL::text
        END AS delivery_address,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text]))) THEN o.recipient_name
            ELSE NULL::text
        END AS recipient_name,
    o.delivery_source,
        CASE
            WHEN ((t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text])) AND (d.captain_id IS NOT NULL)) THEN p.store_name
            ELSE NULL::text
        END AS pickup_store_name,
        CASE
            WHEN ((t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text])) AND (d.captain_id IS NOT NULL)) THEN p.city
            ELSE NULL::text
        END AS pickup_city,
        CASE
            WHEN ((t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text])) AND (d.captain_id IS NOT NULL)) THEN p.address
            ELSE NULL::text
        END AS pickup_address,
    ((t.stage = 'offered'::text) AND (d.target_captain_id IS NOT NULL)) AS targeted,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text]))) THEN o.delivery_latitude
            ELSE NULL::double precision
        END AS delivery_latitude,
        CASE
            WHEN ((d.captain_id IS NOT NULL) AND (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text]))) THEN o.delivery_longitude
            ELSE NULL::double precision
        END AS delivery_longitude,
        CASE
            WHEN ((t.stage = 'offered'::text) AND (d.target_captain_id IS NOT NULL) AND (d.target_vehicle_id IS NOT NULL)) THEN jsonb_build_object('vehicleId', d.target_vehicle_id, 'selectionRevision', d.target_selection_revision, 'identityRevision', d.target_identity_revision)
            WHEN ((t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text])) AND (r.id IS NOT NULL)) THEN jsonb_build_object('vehicleId', r.vehicle_id, 'selectionRevision', r.selection_revision, 'identityRevision', r.identity_revision)
            ELSE NULL::jsonb
        END AS vehicle_binding,
        CASE
            WHEN (t.stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text])) THEN ( SELECT jsonb_build_object('vehicleType', (h.snapshot ->> 'vehicle_type'::text), 'plateNumber', (h.snapshot ->> 'plate_number'::text), 'makeModel', (h.snapshot ->> 'make_model'::text), 'color', (h.snapshot ->> 'color'::text)) AS jsonb_build_object
               FROM (fulfillment.vehicle_assignment_reservations vr
                 JOIN LATERAL ( SELECT vh.snapshot
                       FROM fulfillment.vehicle_registry_history vh
                      WHERE ((vh.vehicle_id = vr.vehicle_id) AND (((vh.snapshot ->> 'identity_revision'::text))::bigint = vr.identity_revision) AND (vh.recorded_at <= vr.created_at))
                      ORDER BY vh.revision DESC
                     LIMIT 1) h ON (true))
              WHERE ((vr.id = d.reservation_id) AND (vr.kind = 'store'::text) AND (vr.task_id = t.order_id)))
            ELSE NULL::jsonb
        END AS assigned_vehicle
   FROM ((((fulfillment.captain_tasks t
     JOIN fulfillment.deliveries d ON ((d.order_id = t.order_id)))
     JOIN commerce.orders o ON ((o.id = t.order_id)))
     LEFT JOIN fulfillment.vehicle_assignment_reservations r ON (((r.id = d.reservation_id) AND (r.kind = 'store'::text) AND (r.task_id = t.order_id) AND (r.captain_person_id = d.captain_id))))
     LEFT JOIN fulfillment.pickup_locations p ON ((p.order_id = t.order_id)));

CREATE TABLE fulfillment.events (
    order_id bigint NOT NULL,
    revision bigint NOT NULL,
    actor_id bigint NOT NULL,
    action text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE VIEW fulfillment.captain_completed_missions AS
 SELECT l.provider_subject,
    d.order_id,
    o.store_id,
    e.recorded_at AS completed_at
   FROM ((((fulfillment.deliveries d
     JOIN fulfillment.captains c ON (((c.person_id = d.captain_id) AND c.active)))
     JOIN identity.identity_links l ON ((l.person_id = c.person_id)))
     JOIN commerce.orders o ON (((o.id = d.order_id) AND (o.status = 'completed'::text))))
     JOIN fulfillment.events e ON (((e.order_id = d.order_id) AND (e.action = 'receive'::text))))
  WHERE (d.stage = 'delivered'::text);

CREATE TABLE fulfillment.captain_maintenance_reminders (
    captain_person_id bigint NOT NULL,
    next_due date,
    revision bigint NOT NULL,
    CONSTRAINT captain_maintenance_reminders_next_due_check CHECK (((next_due IS NULL) OR ((next_due >= '1900-01-01'::date) AND (next_due <= '2090-12-31'::date)))),
    CONSTRAINT captain_maintenance_reminders_revision_check CHECK ((revision > 0))
);

CREATE TABLE fulfillment.legacy_active_task_inventory (
    kind text NOT NULL,
    task_id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    resolved_at timestamp with time zone,
    CONSTRAINT legacy_active_task_inventory_kind_check CHECK ((kind = ANY (ARRAY['store'::text, 'ride'::text, 'parcel'::text]))),
    CONSTRAINT legacy_active_task_inventory_task_id_check CHECK ((task_id > 0))
);

CREATE TABLE fulfillment.live_locations (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    latitude double precision NOT NULL,
    longitude double precision NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT live_locations_latitude_check CHECK (((latitude >= ('-90'::integer)::double precision) AND (latitude <= (90)::double precision))),
    CONSTRAINT live_locations_longitude_check CHECK (((longitude >= ('-180'::integer)::double precision) AND (longitude <= (180)::double precision)))
);

CREATE TABLE fulfillment.location_session_revocations (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    session_id uuid NOT NULL
);

CREATE TABLE fulfillment.location_sessions (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    session_id uuid NOT NULL,
    started_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

ALTER TABLE fulfillment.registered_vehicle_holds ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.registered_vehicle_holds_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE fulfillment.registered_vehicles ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.registered_vehicles_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE fulfillment.shopping_group_commands (
    actor_id bigint NOT NULL,
    request_id uuid NOT NULL,
    operation text NOT NULL,
    input jsonb NOT NULL,
    result jsonb NOT NULL,
    CONSTRAINT shopping_group_commands_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE fulfillment.shopping_group_events (
    id bigint NOT NULL,
    group_id bigint NOT NULL,
    request_id bigint,
    actor_id bigint NOT NULL,
    action text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    condition_note text,
    CONSTRAINT shopping_group_events_condition_note_check CHECK (((condition_note IS NULL) OR ((char_length(condition_note) >= 1) AND (char_length(condition_note) <= 500) AND (condition_note = btrim(condition_note)) AND (condition_note !~ '[[:cntrl:]]'::text))))
);

ALTER TABLE fulfillment.shopping_group_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.shopping_group_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE fulfillment.shopping_group_items (
    group_id bigint NOT NULL,
    request_id bigint NOT NULL,
    request_revision bigint NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    state text DEFAULT 'offered'::text NOT NULL,
    CONSTRAINT shopping_group_items_request_revision_check CHECK ((request_revision > 0)),
    CONSTRAINT shopping_group_items_revision_check CHECK ((revision > 0)),
    CONSTRAINT shopping_group_items_state_check CHECK ((state = ANY (ARRAY['offered'::text, 'at_hub'::text, 'release_pending'::text, 'in_transit'::text, 'return_pending'::text, 'delivered'::text, 'returned'::text, 'cancelled'::text])))
);

CREATE TABLE fulfillment.shopping_group_proof_commands (
    actor_id bigint NOT NULL,
    command_id uuid NOT NULL,
    proof_digest text NOT NULL
);

CREATE TABLE fulfillment.shopping_group_proofs (
    group_id bigint NOT NULL,
    request_id bigint NOT NULL,
    code text,
    code_digest text NOT NULL,
    retry_after timestamp with time zone,
    confirmed_by bigint,
    confirmed_key uuid,
    confirmed_at timestamp with time zone,
    CONSTRAINT shopping_group_proofs_check CHECK ((((confirmed_at IS NULL) = (confirmed_by IS NULL)) AND ((confirmed_at IS NULL) = (confirmed_key IS NULL)))),
    CONSTRAINT shopping_group_proofs_check1 CHECK (((confirmed_at IS NULL) OR (code IS NULL))),
    CONSTRAINT shopping_group_proofs_code_check CHECK (((code IS NULL) OR (code ~ '^[0-9A-F]{8}$'::text)))
);

ALTER TABLE fulfillment.shopping_groups ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.shopping_groups_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE fulfillment.shopping_legacy_custody (
    request_id bigint NOT NULL,
    old_group text,
    person_id bigint,
    old_state text NOT NULL,
    old_revision bigint NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    resolved_by bigint,
    resolution_note text,
    resolution_kind text,
    resolved_at timestamp with time zone,
    CONSTRAINT shopping_legacy_custody_check CHECK ((((resolved_at IS NULL) = (resolved_by IS NULL)) AND ((resolved_at IS NULL) = (resolution_note IS NULL)) AND ((resolved_at IS NULL) = (resolution_kind IS NULL)))),
    CONSTRAINT shopping_legacy_custody_old_revision_check CHECK ((old_revision > 0)),
    CONSTRAINT shopping_legacy_custody_old_state_check CHECK ((old_state = ANY (ARRAY['grouped_assigned'::text, 'delivered'::text]))),
    CONSTRAINT shopping_legacy_custody_resolution_kind_check CHECK ((resolution_kind = ANY (ARRAY['hub'::text, 'customer'::text])))
);

CREATE VIEW fulfillment.store_captains AS
 SELECT l.provider_subject,
    ms.store_id,
    ms.person_id,
    ms.active,
    c.active AS captain_active
   FROM (((((fulfillment.memberships ms
     JOIN fulfillment.captains c ON ((c.person_id = ms.person_id)))
     JOIN merchants.store_owners so ON ((so.store_id = ms.store_id)))
     JOIN merchants.merchants m ON (((m.id = so.merchant_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
     JOIN identity.store_access_grants g ON (((g.store_id = ms.store_id) AND (g.person_id = m.person_id) AND (g.revoked_at IS NULL))));

CREATE TABLE fulfillment.vehicle_assignment_activation (
    id smallint NOT NULL,
    active boolean DEFAULT false NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    activated_by bigint,
    activated_at timestamp with time zone,
    CONSTRAINT vehicle_assignment_activation_check CHECK ((((NOT active) AND (activated_by IS NULL) AND (activated_at IS NULL)) OR (active AND (activated_by IS NOT NULL) AND (activated_at IS NOT NULL)))),
    CONSTRAINT vehicle_assignment_activation_id_check CHECK ((id = 1)),
    CONSTRAINT vehicle_assignment_activation_revision_check CHECK ((revision > 0))
);

CREATE TABLE fulfillment.vehicle_assignment_commands (
    actor_id bigint NOT NULL,
    request_id uuid NOT NULL,
    scope text NOT NULL,
    command jsonb NOT NULL,
    result jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_assignment_commands_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT vehicle_assignment_commands_scope_check CHECK (((char_length(scope) >= 1) AND (char_length(scope) <= 80)))
);

CREATE TABLE fulfillment.vehicle_assignment_document_reviewers (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE fulfillment.vehicle_assignment_operators (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

ALTER TABLE fulfillment.vehicle_assignment_reservations ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_assignment_reservations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE fulfillment.vehicle_document_review_history (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    doc_type text NOT NULL,
    previous_state text NOT NULL,
    previous_note text NOT NULL,
    previous_revision bigint NOT NULL,
    vehicle_revision bigint NOT NULL,
    reason text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_document_review_history_doc_type_check CHECK ((doc_type = ANY (ARRAY['vehicle_registration'::text, 'insurance'::text]))),
    CONSTRAINT vehicle_document_review_history_previous_state_check CHECK ((previous_state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text]))),
    CONSTRAINT vehicle_document_review_history_reason_check CHECK ((reason = ANY (ARRAY['unbound_review'::text, 'vehicle_changed'::text])))
);

ALTER TABLE fulfillment.vehicle_document_review_history ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_document_review_history_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE fulfillment.vehicle_fuel_reports ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_fuel_reports_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE fulfillment.vehicle_identity_authorities (
    namespace text NOT NULL,
    label text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    CONSTRAINT vehicle_identity_authorities_label_check CHECK (((char_length(label) >= 1) AND (char_length(label) <= 120) AND (label !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_identity_authorities_namespace_check CHECK ((namespace ~ '^[a-z][a-z0-9_]{0,79}$'::text))
);

ALTER TABLE fulfillment.vehicle_inspection_reports ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_inspection_reports_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE fulfillment.vehicle_policy_publishers (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE fulfillment.vehicle_registry_commands (
    actor_id bigint NOT NULL,
    request_id uuid NOT NULL,
    command jsonb NOT NULL,
    result jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_registry_commands_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);

ALTER TABLE fulfillment.vehicle_registry_history ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_registry_history_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE fulfillment.vehicle_registry_reviewers (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE fulfillment.vehicle_registry_selections (
    captain_person_id bigint NOT NULL,
    vehicle_id bigint,
    revision bigint NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_registry_selections_revision_check CHECK ((revision > 0))
);

ALTER TABLE fulfillment.vehicle_safety_holds ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_safety_holds_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE fulfillment.vehicle_safety_officers (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE fulfillment.vehicle_service_policies (
    service text NOT NULL,
    version bigint NOT NULL,
    policy jsonb NOT NULL,
    published_by bigint NOT NULL,
    published_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_service_policies_version_check CHECK ((version > 0))
);

CREATE TABLE fulfillment.vehicle_service_policy_heads (
    service text NOT NULL,
    version bigint DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_service_policy_heads_service_check CHECK ((service = ANY (ARRAY['store'::text, 'ride'::text, 'parcel'::text, 'shopping'::text]))),
    CONSTRAINT vehicle_service_policy_heads_version_check CHECK ((version >= 0))
);
