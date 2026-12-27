-- +goose Up
CREATE TABLE fulfillment.delivery_arrivals (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    arrived_at timestamp with time zone NOT NULL,
    alert_mode text NOT NULL,
    reminder_mode text NOT NULL,
    acknowledged_at timestamp with time zone,
    resolved_at timestamp with time zone,
    contact_case_id bigint,
    resolved_by bigint,
    resolution text,
    CONSTRAINT delivery_arrivals_alert_mode_check CHECK ((alert_mode = ANY (ARRAY['sound'::text, 'vibrate'::text, 'silent'::text]))),
    CONSTRAINT delivery_arrivals_check CHECK ((((resolved_at IS NULL) AND (resolved_by IS NULL) AND (resolution IS NULL)) OR ((resolved_at IS NOT NULL) AND (resolved_by IS NOT NULL) AND (resolution IS NOT NULL) AND ((char_length(resolution) >= 1) AND (char_length(resolution) <= 1000)) AND (resolution = btrim(resolution)) AND (resolution !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT delivery_arrivals_check1 CHECK (((acknowledged_at IS NULL) OR (acknowledged_at >= arrived_at))),
    CONSTRAINT delivery_arrivals_check2 CHECK (((resolved_at IS NULL) OR (resolved_at >= (arrived_at + '00:05:00'::interval)))),
    CONSTRAINT delivery_arrivals_reminder_mode_check CHECK ((reminder_mode = ANY (ARRAY['sound'::text, 'vibrate'::text, 'silent'::text])))
);

CREATE TABLE fulfillment.assignment_documents (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_id bigint,
    identity_revision bigint,
    doc_type text NOT NULL,
    doc_number text NOT NULL,
    expires_on date,
    state text DEFAULT 'pending'::text NOT NULL,
    review_note text,
    reviewed_by bigint,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT assignment_documents_check CHECK (((vehicle_id IS NULL) = (identity_revision IS NULL))),
    CONSTRAINT assignment_documents_check1 CHECK (((doc_type = 'driver_license'::text) OR (vehicle_id IS NOT NULL))),
    CONSTRAINT assignment_documents_check2 CHECK (((state <> 'pending'::text) OR (review_note IS NULL))),
    CONSTRAINT assignment_documents_check3 CHECK (((state <> 'rejected'::text) OR (review_note IS NOT NULL))),
    CONSTRAINT assignment_documents_doc_number_check CHECK (((doc_number = btrim(doc_number)) AND ((char_length(doc_number) >= 1) AND (char_length(doc_number) <= 64)) AND (doc_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT assignment_documents_doc_type_check CHECK ((doc_type = ANY (ARRAY['driver_license'::text, 'vehicle_registration'::text, 'insurance'::text]))),
    CONSTRAINT assignment_documents_identity_revision_check CHECK (((identity_revision IS NULL) OR (identity_revision > 0))),
    CONSTRAINT assignment_documents_review_note_check CHECK (((review_note IS NULL) OR ((char_length(review_note) >= 1) AND (char_length(review_note) <= 240) AND (review_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT assignment_documents_revision_check CHECK ((revision > 0)),
    CONSTRAINT assignment_documents_state_check CHECK ((state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text])))
);

CREATE TABLE fulfillment.registered_vehicles (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    color text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    identity_revision bigint DEFAULT 1 NOT NULL,
    verification_state text DEFAULT 'pending'::text NOT NULL,
    review_note text,
    identity_namespace text,
    identity_reference text,
    canonical_vehicle_id bigint,
    legacy_captain_id bigint,
    legacy_revision bigint,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT registered_vehicles_check CHECK (((identity_namespace IS NULL) = (identity_reference IS NULL))),
    CONSTRAINT registered_vehicles_check1 CHECK (((legacy_captain_id IS NULL) = (legacy_revision IS NULL))),
    CONSTRAINT registered_vehicles_check2 CHECK (((legacy_captain_id IS NULL) OR (legacy_captain_id = captain_person_id))),
    CONSTRAINT registered_vehicles_check3 CHECK (((verification_state = 'duplicate'::text) = (canonical_vehicle_id IS NOT NULL))),
    CONSTRAINT registered_vehicles_check4 CHECK (((canonical_vehicle_id IS NULL) OR (canonical_vehicle_id <> id))),
    CONSTRAINT registered_vehicles_check5 CHECK (((verification_state <> 'verified'::text) OR (identity_reference IS NOT NULL))),
    CONSTRAINT registered_vehicles_color_check CHECK (((color = btrim(color)) AND ((char_length(color) >= 1) AND (char_length(color) <= 40)) AND (color !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicles_identity_reference_check CHECK ((identity_reference ~ '^[A-Z0-9]{1,160}$'::text)),
    CONSTRAINT registered_vehicles_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT registered_vehicles_make_model_check CHECK (((make_model = btrim(make_model)) AND ((char_length(make_model) >= 1) AND (char_length(make_model) <= 80)) AND (make_model !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicles_plate_number_check CHECK (((plate_number = btrim(plate_number)) AND ((char_length(plate_number) >= 1) AND (char_length(plate_number) <= 32)) AND (plate_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicles_review_note_check CHECK (((review_note IS NULL) OR ((char_length(review_note) >= 1) AND (char_length(review_note) <= 240) AND (review_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT registered_vehicles_revision_check CHECK ((revision > 0)),
    CONSTRAINT registered_vehicles_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text]))),
    CONSTRAINT registered_vehicles_verification_state_check CHECK ((verification_state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text, 'duplicate'::text])))
);

CREATE TABLE fulfillment.vehicle_fuel_reports (
    id bigint NOT NULL,
    request_id uuid NOT NULL,
    operator_person_id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_revision bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    fuel_type text NOT NULL,
    volume_ml bigint NOT NULL,
    odometer_km bigint NOT NULL,
    fueled_on date NOT NULL,
    reference text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_fuel_reports_fuel_type_check CHECK ((fuel_type = ANY (ARRAY['petrol'::text, 'diesel'::text, 'other'::text]))),
    CONSTRAINT vehicle_fuel_reports_odometer_km_check CHECK (((odometer_km >= 0) AND (odometer_km <= 10000000))),
    CONSTRAINT vehicle_fuel_reports_reference_check CHECK (((char_length(reference) >= 1) AND (char_length(reference) <= 120) AND (reference = btrim(reference)) AND (reference !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_fuel_reports_vehicle_revision_check CHECK ((vehicle_revision > 0)),
    CONSTRAINT vehicle_fuel_reports_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text]))),
    CONSTRAINT vehicle_fuel_reports_volume_ml_check CHECK (((volume_ml >= 1) AND (volume_ml <= 1000000000)))
);

CREATE TABLE fulfillment.vehicle_inspection_reports (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    request_id uuid NOT NULL,
    vehicle_revision bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    findings text NOT NULL,
    notes text NOT NULL,
    reported_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_inspection_reports_check CHECK (((char_length(notes) <= 500) AND ((findings <> 'reported'::text) OR (notes <> ''::text)))),
    CONSTRAINT vehicle_inspection_reports_findings_check CHECK ((findings = ANY (ARRAY['none'::text, 'reported'::text]))),
    CONSTRAINT vehicle_inspection_reports_vehicle_revision_check CHECK ((vehicle_revision > 0)),
    CONSTRAINT vehicle_inspection_reports_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text])))
);

CREATE TABLE fulfillment.legacy_vehicle_hold_bindings (
    legacy_hold_id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    identity_revision bigint NOT NULL,
    note text NOT NULL,
    reconciled_by bigint NOT NULL,
    reconciled_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT legacy_vehicle_hold_bindings_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT legacy_vehicle_hold_bindings_note_check CHECK (((char_length(note) >= 1) AND (char_length(note) <= 500) AND (note = btrim(note)) AND (note !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE fulfillment.registered_vehicle_holds (
    id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    identity_revision bigint NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    reason text NOT NULL,
    return_conditions text NOT NULL,
    placed_by bigint NOT NULL,
    placed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    release_note text,
    released_by bigint,
    released_at timestamp with time zone,
    CONSTRAINT registered_vehicle_holds_check CHECK ((((released_at IS NULL) = (release_note IS NULL)) AND ((released_at IS NULL) = (released_by IS NULL)))),
    CONSTRAINT registered_vehicle_holds_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT registered_vehicle_holds_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicle_holds_release_note_check CHECK (((release_note IS NULL) OR ((char_length(release_note) >= 1) AND (char_length(release_note) <= 500) AND (release_note = btrim(release_note)) AND (release_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT registered_vehicle_holds_return_conditions_check CHECK (((char_length(return_conditions) >= 1) AND (char_length(return_conditions) <= 500) AND (return_conditions = btrim(return_conditions)) AND (return_conditions !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicle_holds_revision_check CHECK ((revision > 0))
);

CREATE TABLE fulfillment.shopping_groups (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    selection_revision bigint NOT NULL,
    identity_revision bigint NOT NULL,
    selected_by bigint NOT NULL,
    state text DEFAULT 'offered'::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    reservation_id bigint,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT shopping_groups_check CHECK (((state = ANY (ARRAY['accepted'::text, 'closed'::text])) = (reservation_id IS NOT NULL))),
    CONSTRAINT shopping_groups_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT shopping_groups_revision_check CHECK ((revision > 0)),
    CONSTRAINT shopping_groups_selection_revision_check CHECK ((selection_revision > 0)),
    CONSTRAINT shopping_groups_state_check CHECK ((state = ANY (ARRAY['offered'::text, 'accepted'::text, 'closed'::text, 'cancelled'::text, 'declined'::text])))
);

CREATE TABLE fulfillment.captain_vehicle_documents (
    captain_person_id bigint NOT NULL,
    doc_type text NOT NULL,
    document_number text NOT NULL,
    expires_on date,
    verification_state text DEFAULT 'pending'::text NOT NULL,
    review_note text DEFAULT ''::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT captain_vehicle_documents_doc_type_check CHECK ((doc_type = ANY (ARRAY['driver_license'::text, 'vehicle_registration'::text, 'insurance'::text]))),
    CONSTRAINT captain_vehicle_documents_document_number_check CHECK (((document_number = btrim(document_number)) AND ((char_length(document_number) >= 1) AND (char_length(document_number) <= 64)) AND (document_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicle_documents_review_note_check CHECK ((char_length(review_note) <= 240)),
    CONSTRAINT captain_vehicle_documents_revision_check CHECK ((revision >= 1)),
    CONSTRAINT captain_vehicle_documents_verification_state_check CHECK ((verification_state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text])))
);

CREATE TABLE fulfillment.captain_vehicles (
    captain_person_id bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    color text NOT NULL,
    verification_state text DEFAULT 'pending'::text NOT NULL,
    review_note text DEFAULT ''::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT captain_vehicles_color_check CHECK (((color = btrim(color)) AND ((char_length(color) >= 1) AND (char_length(color) <= 40)) AND (color !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicles_make_model_check CHECK (((make_model = btrim(make_model)) AND ((char_length(make_model) >= 1) AND (char_length(make_model) <= 80)) AND (make_model !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicles_plate_number_check CHECK (((plate_number = btrim(plate_number)) AND ((char_length(plate_number) >= 1) AND (char_length(plate_number) <= 32)) AND (plate_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicles_review_note_check CHECK ((char_length(review_note) <= 240)),
    CONSTRAINT captain_vehicles_revision_check CHECK ((revision >= 1)),
    CONSTRAINT captain_vehicles_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text]))),
    CONSTRAINT captain_vehicles_verification_state_check CHECK ((verification_state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text])))
);

CREATE TABLE fulfillment.vehicle_safety_holds (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    place_request_id uuid NOT NULL,
    placed_by_operator_id bigint NOT NULL,
    placed_vehicle_revision bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    reason text NOT NULL,
    return_conditions text NOT NULL,
    placed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    release_request_id uuid,
    released_by_operator_id bigint,
    released_vehicle_revision bigint,
    release_note text,
    released_at timestamp with time zone,
    CONSTRAINT vehicle_safety_holds_check CHECK ((((released_at IS NULL) = (release_request_id IS NULL)) AND ((released_at IS NULL) = (released_by_operator_id IS NULL)) AND ((released_at IS NULL) = (released_vehicle_revision IS NULL)) AND ((released_at IS NULL) = (release_note IS NULL)))),
    CONSTRAINT vehicle_safety_holds_placed_vehicle_revision_check CHECK ((placed_vehicle_revision > 0)),
    CONSTRAINT vehicle_safety_holds_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_safety_holds_release_note_check CHECK (((release_note IS NULL) OR ((char_length(release_note) >= 1) AND (char_length(release_note) <= 500) AND (release_note = btrim(release_note)) AND (release_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT vehicle_safety_holds_released_vehicle_revision_check CHECK (((released_vehicle_revision IS NULL) OR (released_vehicle_revision > 0))),
    CONSTRAINT vehicle_safety_holds_return_conditions_check CHECK (((char_length(return_conditions) >= 1) AND (char_length(return_conditions) <= 500) AND (return_conditions = btrim(return_conditions)) AND (return_conditions !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_safety_holds_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text])))
);

CREATE TABLE fulfillment.deliveries (
    order_id bigint NOT NULL,
    captain_id bigint,
    stage text NOT NULL,
    handoff_code text,
    retry_after timestamp with time zone,
    offer_expires_at timestamp with time zone,
    target_captain_id bigint,
    assignment_fenced boolean DEFAULT true NOT NULL,
    reservation_id bigint,
    target_vehicle_id bigint,
    target_selection_revision bigint,
    target_identity_revision bigint,
    CONSTRAINT deadline_only_while_offered CHECK ((((stage = 'offered'::text) = (offer_expires_at IS NOT NULL)) AND (isfinite(offer_expires_at) IS NOT FALSE))),
    CONSTRAINT deliveries_check CHECK (((stage = ANY (ARRAY['offered'::text, 'withdrawn'::text])) = (captain_id IS NULL))),
    CONSTRAINT deliveries_stage_check CHECK ((stage = ANY (ARRAY['withdrawn'::text, 'offered'::text, 'assigned'::text, 'authorized'::text, 'picked_up'::text, 'delivered'::text]))),
    CONSTRAINT deliveries_target_identity_revision_check CHECK (((target_identity_revision IS NULL) OR (target_identity_revision > 0))),
    CONSTRAINT deliveries_target_selection_revision_check CHECK (((target_selection_revision IS NULL) OR (target_selection_revision > 0))),
    CONSTRAINT handoff_only_in_custody CHECK (((stage = 'picked_up'::text) = (handoff_code IS NOT NULL))),
    CONSTRAINT target_only_while_offered CHECK (((target_captain_id IS NULL) OR (stage = 'offered'::text)))
);

CREATE TABLE fulfillment.vehicle_assignment_reservations (
    id bigint NOT NULL,
    kind text NOT NULL,
    task_id bigint NOT NULL,
    claim_revision bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    selection_revision bigint NOT NULL,
    identity_revision bigint NOT NULL,
    policy_version bigint NOT NULL,
    released_at timestamp with time zone,
    release_outcome text,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_assignment_reservations_check CHECK (((released_at IS NULL) = (release_outcome IS NULL))),
    CONSTRAINT vehicle_assignment_reservations_claim_revision_check CHECK ((claim_revision > 0)),
    CONSTRAINT vehicle_assignment_reservations_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT vehicle_assignment_reservations_kind_check CHECK ((kind = ANY (ARRAY['store'::text, 'ride'::text, 'parcel'::text, 'shopping'::text]))),
    CONSTRAINT vehicle_assignment_reservations_policy_version_check CHECK ((policy_version > 0)),
    CONSTRAINT vehicle_assignment_reservations_release_outcome_check CHECK (((release_outcome IS NULL) OR ((char_length(release_outcome) >= 1) AND (char_length(release_outcome) <= 64)))),
    CONSTRAINT vehicle_assignment_reservations_selection_revision_check CHECK ((selection_revision > 0)),
    CONSTRAINT vehicle_assignment_reservations_task_id_check CHECK ((task_id > 0))
);

CREATE TABLE fulfillment.vehicle_registry_history (
    id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    revision bigint NOT NULL,
    snapshot jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE fulfillment.arrival_challenges (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    challenge_id uuid NOT NULL,
    expires_at timestamp with time zone NOT NULL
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

CREATE TABLE fulfillment.memberships (
    person_id bigint NOT NULL,
    store_id bigint NOT NULL,
    active boolean NOT NULL
);

CREATE TABLE fulfillment.pickup_locations (
    order_id bigint NOT NULL,
    store_name text NOT NULL,
    city text NOT NULL,
    address text NOT NULL,
    CONSTRAINT pickup_locations_address_check CHECK (((char_length(address) >= 1) AND (char_length(address) <= 240))),
    CONSTRAINT pickup_locations_city_check CHECK (((char_length(city) >= 1) AND (char_length(city) <= 100))),
    CONSTRAINT pickup_locations_store_name_check CHECK (((char_length(store_name) >= 1) AND (char_length(store_name) <= 100)))
);

CREATE TABLE fulfillment.events (
    order_id bigint NOT NULL,
    revision bigint NOT NULL,
    actor_id bigint NOT NULL,
    action text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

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

CREATE TABLE fulfillment.vehicle_identity_authorities (
    namespace text NOT NULL,
    label text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    CONSTRAINT vehicle_identity_authorities_label_check CHECK (((char_length(label) >= 1) AND (char_length(label) <= 120) AND (label !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_identity_authorities_namespace_check CHECK ((namespace ~ '^[a-z][a-z0-9_]{0,79}$'::text))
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

ALTER TABLE fulfillment.assignment_documents ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.assignment_documents_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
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

ALTER TABLE fulfillment.shopping_group_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.shopping_group_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE fulfillment.shopping_groups ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.shopping_groups_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE fulfillment.vehicle_assignment_reservations ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_assignment_reservations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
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

ALTER TABLE fulfillment.vehicle_inspection_reports ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_inspection_reports_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE fulfillment.vehicle_registry_history ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_registry_history_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE fulfillment.vehicle_safety_holds ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_safety_holds_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

INSERT INTO fulfillment.vehicle_assignment_activation (id, active, revision, activated_by, activated_at) VALUES
	(1, false, 1, NULL, NULL);

INSERT INTO fulfillment.vehicle_service_policy_heads (service, version, updated_at) VALUES
	('store', 0, CURRENT_TIMESTAMP),
	('ride', 0, CURRENT_TIMESTAMP),
	('parcel', 0, CURRENT_TIMESTAMP),
	('shopping', 0, CURRENT_TIMESTAMP);
