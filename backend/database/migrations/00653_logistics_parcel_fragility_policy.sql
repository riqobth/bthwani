-- +goose Up
ALTER TABLE logistics.parcel_policy_versions
  ADD COLUMN allow_fragile boolean NOT NULL DEFAULT true;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.check_parcel_policy() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p logistics.parcel_policy_versions;
BEGIN
  IF TG_OP='UPDATE' THEN
    IF NEW.parcel_policy_version IS DISTINCT FROM OLD.parcel_policy_version OR
       (OLD.parcel_policy_version IS NOT NULL AND
        (NEW.item_type,NEW.size_class,NEW.weight_grams,NEW.fragile) IS DISTINCT FROM
        (OLD.item_type,OLD.size_class,OLD.weight_grams,OLD.fragile)) THEN
      RAISE EXCEPTION 'parcel policy commitment is immutable' USING ERRCODE='40001';
    END IF;
    IF NEW.status<>'returned' OR OLD.status='returned' THEN RETURN NEW; END IF;
  END IF;
  IF NEW.parcel_policy_version IS NULL THEN RETURN NEW; END IF;
  SELECT * INTO STRICT p FROM logistics.parcel_policy_versions WHERE version=NEW.parcel_policy_version;
  IF TG_OP='INSERT' THEN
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.parcel_policy_json(p logistics.parcel_policy_versions) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT jsonb_build_object('version',p.version,'allowedItemTypes',p.allowed_item_types,
    'allowedSizeClasses',p.allowed_size_classes,'maxWeightGrams',p.max_weight_grams,
    'allowFragile',p.allow_fragile,'returnReasons',p.return_reasons,'publishedAt',p.published_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.parcel_policy_json(p logistics.parcel_policy_versions) FROM PUBLIC;

DROP FUNCTION logistics.publish_parcel_policy(uuid,uuid,bigint,text[],text[],integer,text[]);
-- +goose StatementBegin
CREATE FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint, item_types text[], size_classes text[], max_grams integer, fragile_allowed boolean, reasons text[]) RETURNS jsonb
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
    OR fragile_allowed IS NULL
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
    IF (p.previous_version,p.allowed_item_types,p.allowed_size_classes,p.max_weight_grams,p.allow_fragile,
        p.return_reasons,p.published_by)
       IS DISTINCT FROM (expected_version,items,sizes,max_grams,fragile_allowed,returns,actor)
    THEN RAISE EXCEPTION 'conflicting parcel policy request' USING ERRCODE='23505'; END IF;
    RETURN logistics.parcel_policy_json(p);
  END IF;
  IF current_version<>expected_version THEN
    RAISE EXCEPTION 'parcel policy version changed' USING ERRCODE='40001';
  END IF;
  INSERT INTO logistics.parcel_policy_versions(request_id,previous_version,allowed_item_types,allowed_size_classes,
    max_weight_grams,allow_fragile,return_reasons,published_by)
  VALUES(request_key,expected_version,items,sizes,max_grams,fragile_allowed,returns,actor) RETURNING * INTO p;
  UPDATE logistics.parcel_policy_head SET version=p.version WHERE singleton;
  RETURN logistics.parcel_policy_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint, item_types text[], size_classes text[], max_grams integer, fragile_allowed boolean, reasons text[]) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint, item_types text[], size_classes text[], max_grams integer, fragile_allowed boolean, reasons text[]) TO scope_runtime;

-- +goose Down
-- The development migration stream is rebuilt from source when needed.
