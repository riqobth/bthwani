-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION logistics.check_parcel_policy() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p logistics.parcel_policy_versions;
BEGIN
  IF TG_OP='UPDATE' THEN
    IF NEW.parcel_policy_version IS DISTINCT FROM OLD.parcel_policy_version OR
       (OLD.parcel_policy_version IS NOT NULL AND
        (NEW.item_type,NEW.size_class,NEW.weight_grams) IS DISTINCT FROM (OLD.item_type,OLD.size_class,OLD.weight_grams))
    THEN RAISE EXCEPTION 'parcel policy commitment is immutable' USING ERRCODE='40001'; END IF;
    IF NEW.status<>'returned' OR OLD.status='returned' THEN RETURN NEW; END IF;
  END IF;
  IF NEW.parcel_policy_version IS NULL THEN RETURN NEW; END IF;
  SELECT * INTO STRICT p FROM logistics.parcel_policy_versions WHERE version=NEW.parcel_policy_version;
  IF TG_OP='INSERT' THEN
    IF NEW.item_type IS NULL OR NOT NEW.item_type=ANY(p.allowed_item_types)
       OR NEW.size_class IS NULL OR NOT NEW.size_class=ANY(p.allowed_size_classes)
       OR NEW.weight_grams IS NULL OR NEW.weight_grams>p.max_weight_grams THEN
      RAISE EXCEPTION 'parcel payload is not permitted by the published policy' USING ERRCODE='22023';
    END IF;
  ELSIF NEW.exception_reason IS NULL OR NOT NEW.exception_reason=ANY(p.return_reasons) THEN
    RAISE EXCEPTION 'parcel return is not permitted by the committed policy' USING ERRCODE='40001';
  END IF;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.check_parcel_policy() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION logistics.get_parcel_policy(subject uuid, operator_view boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p logistics.parcel_policy_versions;
BEGIN
  IF logistics.parcel_policy_actor(subject,coalesce(operator_view,true)) IS NULL THEN
    RAISE EXCEPTION 'parcel policy access denied' USING ERRCODE='42501';
  END IF;
  SELECT v.* INTO p FROM logistics.parcel_policy_head h
    JOIN logistics.parcel_policy_versions v ON v.version=h.version WHERE h.singleton;
  IF NOT FOUND THEN RETURN 'null'::jsonb; END IF;
  RETURN logistics.parcel_policy_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.get_parcel_policy(subject uuid, operator_view boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.get_parcel_policy(subject uuid, operator_view boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.keep_parcel_policy_version() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  RAISE EXCEPTION 'parcel policy versions are immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.keep_parcel_policy_version() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION logistics.parcel_policy_actor(subject uuid, require_operator boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
  IF require_operator THEN
    SELECT o.person_id INTO actor FROM identity.identity_links l
      JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
      WHERE l.provider_subject=subject FOR SHARE OF l,o;
  ELSE
    SELECT l.person_id INTO actor FROM identity.identity_links l WHERE l.provider_subject=subject;
  END IF;
  RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.parcel_policy_actor(subject uuid, require_operator boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION logistics.parcel_policy_json(p logistics.parcel_policy_versions) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT jsonb_build_object('version',p.version,'allowedItemTypes',p.allowed_item_types,
    'allowedSizeClasses',p.allowed_size_classes,'maxWeightGrams',p.max_weight_grams,
    'returnReasons',p.return_reasons,'publishedAt',p.published_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.parcel_policy_json(p logistics.parcel_policy_versions) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint, item_types text[], size_classes text[], max_grams integer, reasons text[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; current_version bigint; p logistics.parcel_policy_versions;
  items text[]; sizes text[]; returns text[];
BEGIN
  actor:=logistics.parcel_policy_actor(subject,true);
  IF actor IS NULL THEN RAISE EXCEPTION 'operator required' USING ERRCODE='42501'; END IF;
  IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'
    OR expected_version IS NULL OR expected_version NOT BETWEEN 0 AND 9007199254740990
    OR item_types IS NULL OR cardinality(item_types)=0 OR array_ndims(item_types)<>1
    OR array_position(item_types,NULL) IS NOT NULL
    OR NOT item_types <@ ARRAY['documents','food','electronics','clothing','other']::text[]
    OR size_classes IS NULL OR cardinality(size_classes)=0 OR array_ndims(size_classes)<>1
    OR array_position(size_classes,NULL) IS NOT NULL
    OR NOT size_classes <@ ARRAY['small','medium','large','oversized']::text[]
    OR max_grams IS NULL OR max_grams NOT BETWEEN 1 AND 500000
    OR reasons IS NULL OR (cardinality(reasons)>0 AND array_ndims(reasons)<>1)
    OR array_position(reasons,NULL) IS NOT NULL
    OR NOT reasons <@ ARRAY['recipient_unavailable','invalid_address','recipient_refused','damaged','other']::text[]
  THEN RAISE EXCEPTION 'invalid parcel policy' USING ERRCODE='22023'; END IF;
  SELECT array_agg(DISTINCT x ORDER BY x) INTO items FROM unnest(item_types) x;
  SELECT array_agg(DISTINCT x ORDER BY x) INTO sizes FROM unnest(size_classes) x;
  SELECT coalesce(array_agg(DISTINCT x ORDER BY x),ARRAY[]::text[]) INTO returns FROM unnest(reasons) x;
  SELECT coalesce(h.version,0) INTO current_version FROM logistics.parcel_policy_head h WHERE h.singleton FOR UPDATE;
  SELECT * INTO p FROM logistics.parcel_policy_versions v WHERE v.request_id=request_key;
  IF FOUND THEN
    IF (p.previous_version,p.allowed_item_types,p.allowed_size_classes,p.max_weight_grams,p.return_reasons,p.published_by)
      IS DISTINCT FROM (expected_version,items,sizes,max_grams,returns,actor)
    THEN RAISE EXCEPTION 'conflicting parcel policy request' USING ERRCODE='23505'; END IF;
    RETURN logistics.parcel_policy_json(p);
  END IF;
  IF current_version<>expected_version THEN
    RAISE EXCEPTION 'parcel policy version changed' USING ERRCODE='40001';
  END IF;
  INSERT INTO logistics.parcel_policy_versions(request_id,previous_version,allowed_item_types,allowed_size_classes,
    max_weight_grams,return_reasons,published_by)
  VALUES(request_key,expected_version,items,sizes,max_grams,returns,actor) RETURNING * INTO p;
  UPDATE logistics.parcel_policy_head SET version=p.version WHERE singleton;
  RETURN logistics.parcel_policy_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint, item_types text[], size_classes text[], max_grams integer, reasons text[]) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint, item_types text[], size_classes text[], max_grams integer, reasons text[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.snapshot_parcel_policy() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  -- Serialize publication with new commitments. A duplicate insert can run
  -- this trigger, but only an actual insertion runs the validation trigger.
  SELECT h.version INTO NEW.parcel_policy_version FROM logistics.parcel_policy_head h WHERE h.singleton FOR SHARE;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.snapshot_parcel_policy() FROM PUBLIC;
