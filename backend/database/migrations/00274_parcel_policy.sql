-- +goose Up
-- No policy is installed by this migration. An authorized Operator must
-- explicitly publish the values before new parcels are subject to them.
CREATE TABLE logistics.parcel_policy_versions (
  version bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK(version BETWEEN 1 AND 9007199254740991),
  request_id uuid NOT NULL UNIQUE CHECK(request_id <> '00000000-0000-0000-0000-000000000000'),
  previous_version bigint NOT NULL CHECK(previous_version BETWEEN 0 AND 9007199254740991),
  allowed_item_types text[] NOT NULL,
  allowed_size_classes text[] NOT NULL,
  max_weight_grams integer NOT NULL CHECK(max_weight_grams BETWEEN 1 AND 500000),
  return_reasons text[] NOT NULL,
  published_by bigint NOT NULL REFERENCES identity.people(id),
  published_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK(cardinality(allowed_item_types)>0 AND array_ndims(allowed_item_types)=1
    AND array_position(allowed_item_types,NULL) IS NULL
    AND allowed_item_types <@ ARRAY['documents','food','electronics','clothing','other']::text[]),
  CHECK(cardinality(allowed_size_classes)>0 AND array_ndims(allowed_size_classes)=1
    AND array_position(allowed_size_classes,NULL) IS NULL
    AND allowed_size_classes <@ ARRAY['small','medium','large','oversized']::text[]),
  CHECK((cardinality(return_reasons)=0 OR array_ndims(return_reasons)=1)
    AND array_position(return_reasons,NULL) IS NULL
    AND return_reasons <@ ARRAY['recipient_unavailable','invalid_address','recipient_refused','damaged','other']::text[])
);
CREATE TABLE logistics.parcel_policy_head (
  singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
  version bigint REFERENCES logistics.parcel_policy_versions(version)
);
INSERT INTO logistics.parcel_policy_head(singleton,version) VALUES(true,NULL);
ALTER TABLE logistics.parcel_requests ADD COLUMN parcel_policy_version bigint
  REFERENCES logistics.parcel_policy_versions(version);
REVOKE ALL ON logistics.parcel_policy_versions,logistics.parcel_policy_head FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.parcel_policy_json(p logistics.parcel_policy_versions) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
  SELECT jsonb_build_object('version',p.version,'allowedItemTypes',p.allowed_item_types,
    'allowedSizeClasses',p.allowed_size_classes,'maxWeightGrams',p.max_weight_grams,
    'returnReasons',p.return_reasons,'publishedAt',p.published_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.parcel_policy_json(logistics.parcel_policy_versions) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.parcel_policy_actor(subject uuid, require_operator boolean) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION logistics.parcel_policy_actor(uuid,boolean) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.get_parcel_policy(subject uuid, operator_view boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION logistics.get_parcel_policy(uuid,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.get_parcel_policy(uuid,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint,
  item_types text[], size_classes text[], max_grams integer, reasons text[]) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION logistics.publish_parcel_policy(uuid,uuid,bigint,text[],text[],integer,text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.publish_parcel_policy(uuid,uuid,bigint,text[],text[],integer,text[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.keep_parcel_policy_version() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
  RAISE EXCEPTION 'parcel policy versions are immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.keep_parcel_policy_version() FROM PUBLIC,scope_runtime;
CREATE TRIGGER preserve_parcel_policy_version BEFORE UPDATE OR DELETE ON logistics.parcel_policy_versions
  FOR EACH ROW EXECUTE FUNCTION logistics.keep_parcel_policy_version();

-- +goose StatementBegin
CREATE FUNCTION logistics.snapshot_parcel_policy() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  -- Serialize publication with new commitments. A duplicate insert can run
  -- this trigger, but only an actual insertion runs the validation trigger.
  SELECT h.version INTO NEW.parcel_policy_version FROM logistics.parcel_policy_head h WHERE h.singleton FOR SHARE;
  RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.snapshot_parcel_policy() FROM PUBLIC,scope_runtime;
CREATE TRIGGER snapshot_parcel_policy BEFORE INSERT ON logistics.parcel_requests
  FOR EACH ROW EXECUTE FUNCTION logistics.snapshot_parcel_policy();

-- +goose StatementBegin
CREATE FUNCTION logistics.check_parcel_policy() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION logistics.check_parcel_policy() FROM PUBLIC,scope_runtime;
-- AFTER INSERT avoids revalidating an existing request against a newer policy
-- during ON CONFLICT replay. Status changes use the original policy version.
CREATE TRIGGER validate_new_parcel_policy AFTER INSERT ON logistics.parcel_requests
  FOR EACH ROW EXECUTE FUNCTION logistics.check_parcel_policy();
CREATE TRIGGER validate_parcel_policy_transition BEFORE UPDATE OF status,parcel_policy_version,item_type,size_class,weight_grams
  ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION logistics.check_parcel_policy();

-- Only the full authorized parcel projection includes the committed policy.
-- Unassigned Captain offers use their separate, limited projection.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.parcel_json(p logistics.parcel_requests) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
  SELECT jsonb_build_object(
    'id',p.id,'customerPersonId',p.customer_person_id,'captainPersonId',p.captain_person_id,
    'pickupAreaId',p.pickup_area_id,'pickupAddress',p.pickup_address,
    'pickupAccessNote',p.pickup_access_note,'pickupLatitude',p.pickup_latitude,'pickupLongitude',p.pickup_longitude,
    'dropoffAreaId',p.dropoff_area_id,'dropoffAddress',p.dropoff_address,
    'dropoffAccessNote',p.dropoff_access_note,'dropoffLatitude',p.dropoff_latitude,'dropoffLongitude',p.dropoff_longitude,
    'recipientName',p.recipient_name,'parcelDescription',p.parcel_description,
    'itemType',p.item_type,'sizeClass',p.size_class,'weightGrams',p.weight_grams,'fragile',p.fragile,
    'status',p.status,'quoteMinor',p.quote_minor,'quoteCurrency',p.quote_currency,'quoteExpiresAt',p.quote_expires_at,
    'operatorNote',p.operator_note,'quoteApproved',p.quote_approved_revision IS NOT NULL,
    'exceptionReason',p.exception_reason,'exceptionNote',p.exception_note,'exceptionCount',p.exception_count,
    'exceptionAt',p.exception_at,'revision',p.revision,'createdAt',p.created_at,'updatedAt',p.updated_at,
    'parcelPolicyVersion',p.parcel_policy_version,
    'parcelPolicyReturnReasons',(SELECT to_jsonb(v.return_reasons)
      FROM logistics.parcel_policy_versions v WHERE v.version=p.parcel_policy_version)
  );
$$;
-- +goose StatementEnd

-- +goose Down
-- Forward recovery preserves policy versions and committed parcel decisions.
