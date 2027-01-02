-- +goose Up

-- Customer requests may stay unclassified until order management reviews them.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.snapshot_parcel_policy() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NEW.item_type IS NULL OR NEW.size_class IS NULL OR NEW.weight_grams IS NULL THEN
    NEW.parcel_policy_version := NULL;
    RETURN NEW;
  END IF;
  SELECT h.version INTO NEW.parcel_policy_version
    FROM logistics.parcel_policy_head h WHERE h.singleton FOR SHARE;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.snapshot_parcel_policy() FROM PUBLIC;

-- Let an Operator classify a still-unquoted request once, then enforce and
-- freeze the policy snapshot before a quote becomes visible to the Customer.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.check_parcel_policy() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p logistics.parcel_policy_versions; needs_validation boolean := false;
BEGIN
  IF NEW.status='quoted' AND NEW.parcel_policy_version IS NULL THEN
    RAISE EXCEPTION 'parcel classification required before quote' USING ERRCODE='22023';
  END IF;
  IF TG_OP='UPDATE' THEN
    IF OLD.parcel_policy_version IS NOT NULL AND
       (NEW.parcel_policy_version IS DISTINCT FROM OLD.parcel_policy_version OR
        (NEW.item_type,NEW.size_class,NEW.weight_grams,NEW.fragile) IS DISTINCT FROM
        (OLD.item_type,OLD.size_class,OLD.weight_grams,OLD.fragile)) THEN
      RAISE EXCEPTION 'parcel policy commitment is immutable' USING ERRCODE='40001';
    END IF;
    needs_validation := OLD.parcel_policy_version IS NULL AND NEW.parcel_policy_version IS NOT NULL;
    IF NOT needs_validation AND (NEW.status<>'returned' OR OLD.status='returned') THEN RETURN NEW; END IF;
  ELSE
    needs_validation := true;
  END IF;
  IF NEW.parcel_policy_version IS NULL THEN RETURN NEW; END IF;
  SELECT * INTO STRICT p FROM logistics.parcel_policy_versions WHERE version=NEW.parcel_policy_version;
  IF needs_validation THEN
    IF NEW.item_type IS NULL OR NOT NEW.item_type=ANY(p.allowed_item_types)
       OR NEW.size_class IS NULL OR NOT NEW.size_class=ANY(p.allowed_size_classes)
       OR NEW.weight_grams IS NULL OR NEW.weight_grams>p.max_weight_grams
       OR (NEW.fragile AND NOT p.allow_fragile) THEN
      RAISE EXCEPTION 'parcel payload not permitted by published policy' USING ERRCODE='22023';
    END IF;
  ELSIF NEW.exception_reason IS NULL OR NOT NEW.exception_reason=ANY(p.return_reasons) THEN
    RAISE EXCEPTION 'parcel return not permitted by committed policy' USING ERRCODE='40001';
  END IF;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.check_parcel_policy() FROM PUBLIC;

DROP FUNCTION logistics.operator_update_parcel_expiry(bigint,bigint,text,bigint,text,text,timestamptz);
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.operator_update_parcel_expiry(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text, expires_at timestamp with time zone, p_item_type text, p_size_class text, p_weight_grams integer, p_fragile boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $$
DECLARE existing logistics.parcel_requests; current_policy bigint; result jsonb;
BEGIN
  SELECT * INTO existing FROM logistics.parcel_requests WHERE id=target_id FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF expected_revision IS NULL OR existing.revision<>expected_revision OR existing.status NOT IN ('requested','quoted')
     OR existing.captain_person_id IS NOT NULL THEN
    RAISE EXCEPTION 'parcel revision or custody conflict' USING ERRCODE='40001';
  END IF;
  IF next_status='quoted' THEN
    IF p_item_type IS NULL OR p_item_type NOT IN ('documents','food','electronics','clothing','other')
       OR p_size_class IS NULL OR p_size_class NOT IN ('small','medium','large','oversized')
       OR p_weight_grams IS NULL OR p_weight_grams NOT BETWEEN 1 AND 500000 OR p_fragile IS NULL THEN
      RAISE EXCEPTION 'parcel classification required before quote' USING ERRCODE='22023';
    END IF;
    SELECT version INTO current_policy FROM logistics.parcel_policy_head WHERE singleton FOR SHARE;
    IF current_policy IS NULL THEN RAISE EXCEPTION 'parcel policy unavailable' USING ERRCODE='22023'; END IF;
    IF existing.parcel_policy_version IS NULL THEN
      UPDATE logistics.parcel_requests SET item_type=p_item_type, size_class=p_size_class,
        weight_grams=p_weight_grams, fragile=p_fragile, parcel_policy_version=current_policy
        WHERE id=target_id;
    ELSIF (existing.item_type,existing.size_class,existing.weight_grams,existing.fragile)
        IS DISTINCT FROM (p_item_type,p_size_class,p_weight_grams,p_fragile) THEN
      RAISE EXCEPTION 'committed parcel details are immutable' USING ERRCODE='40001';
    END IF;
  END IF;
  result:=logistics.operator_update_parcel(target_id,expected_revision,next_status,q_minor,q_currency,note);
  IF result IS NULL THEN RETURN NULL; END IF;
  IF next_status='quoted' AND expires_at IS NOT NULL THEN
    IF expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'quote deadline passed' USING ERRCODE='22023'; END IF;
    UPDATE logistics.parcel_requests SET quote_expires_at=expires_at WHERE id=target_id RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
  END IF;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_update_parcel_expiry(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text, expires_at timestamp with time zone, p_item_type text, p_size_class text, p_weight_grams integer, p_fragile boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_update_parcel_expiry(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text, expires_at timestamp with time zone, p_item_type text, p_size_class text, p_weight_grams integer, p_fragile boolean) TO scope_runtime;

-- +goose Down
-- The development migration stream is rebuilt from source when needed.
