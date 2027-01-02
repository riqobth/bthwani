-- +goose Up
ALTER TABLE content.banners
 DROP CONSTRAINT banners_placement_check,
 DROP CONSTRAINT banners_placement_destination_check,
 ADD CONSTRAINT banners_placement_check CHECK (placement IN ('discovery','discovery_offers','reservations')),
 ADD CONSTRAINT banners_placement_destination_check CHECK (
  (placement='discovery' AND destination_kind IN ('none','browse','parcels','rides','reservations','store')) OR
  (placement='discovery_offers' AND destination_kind='store') OR
  (placement='reservations' AND destination_kind IN ('none','reservation_offer')));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.valid_banner_destination(p_placement text, p_destination jsonb) RETURNS boolean
LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
    SELECT CASE
      WHEN jsonb_typeof(p_destination)<>'object' OR jsonb_typeof(p_destination->'kind')<>'string' THEN false
      WHEN p_placement='discovery' AND p_destination->>'kind' IN ('none','browse','parcels','rides','reservations')
        THEN p_destination-'kind'='{}'::jsonb
      WHEN p_placement IN ('discovery','discovery_offers') AND p_destination->>'kind'='store'
        THEN p_destination-'kind'-'storeId'='{}'::jsonb
          AND jsonb_typeof(p_destination->'storeId')='number'
          AND (p_destination->>'storeId') ~ '^[1-9][0-9]{0,15}$'
          AND (p_destination->>'storeId')::numeric<=9007199254740991
      WHEN p_placement='reservations' AND p_destination->>'kind'='none'
        THEN p_destination-'kind'='{}'::jsonb
      WHEN p_placement='reservations' AND p_destination->>'kind'='reservation_offer'
        THEN p_destination-'kind'-'storeId'-'offerId'='{}'::jsonb
          AND jsonb_typeof(p_destination->'storeId')='number'
          AND jsonb_typeof(p_destination->'offerId')='number'
          AND (p_destination->>'storeId') ~ '^[1-9][0-9]{0,15}$'
          AND (p_destination->>'offerId') ~ '^[1-9][0-9]{0,15}$'
          AND (p_destination->>'storeId')::numeric<=9007199254740991
          AND (p_destination->>'offerId')::numeric<=9007199254740991
      ELSE false
    END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.valid_banner_destination(p_placement text, p_destination jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION content.valid_banner_destination(p_placement text, p_destination jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.eligible_published_banners(p_placement text) RETURNS SETOF content.banners
LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT b.* FROM content.banners b WHERE b.placement=p_placement AND b.status='published'
  AND (b.starts_at IS NULL OR b.starts_at<=statement_timestamp())
  AND (b.ends_at IS NULL OR b.ends_at>statement_timestamp())
  AND (b.destination_kind<>'store' OR EXISTS(
      SELECT FROM merchants.discoverable_stores s WHERE s.id=b.destination_store_id))
  AND (b.destination_kind<>'reservation_offer' OR
      reservations.public_banner_offer_eligible(b.destination_store_id,b.destination_offer_id))
  AND (b.placement<>'discovery_offers' OR coalesce((
      SELECT h.digest FROM content.banner_image_history h WHERE h.banner_id=b.id
      ORDER BY h.banner_revision DESC LIMIT 1),'')<>'');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.eligible_published_banners(p_placement text) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.operator_create_banner(p_subject uuid, p_request_id uuid, p_placement text, p_title text, p_subtitle text, p_cta text, p_destination jsonb, p_tone text, p_status text, p_sort integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
 norm_title text:=btrim(coalesce(p_title,'')); norm_sub text:=btrim(coalesce(p_subtitle,''));
 norm_cta text:=btrim(coalesce(p_cta,'')); payload jsonb; prior content.banner_creations%ROWTYPE;
 row_out content.banners%ROWTYPE; destination_store bigint; destination_offer bigint;
BEGIN
 IF p_subject IS NULL OR p_request_id IS NULL OR p_request_id='00000000-0000-0000-0000-000000000000' OR
   p_placement NOT IN ('discovery','discovery_offers','reservations') OR NOT content.valid_banner_destination(p_placement,p_destination) OR
   char_length(norm_title) NOT BETWEEN 1 AND 120 OR norm_title ~ '[[:cntrl:]]' OR
   char_length(norm_sub)>240 OR norm_sub ~ '[[:cntrl:]]' OR char_length(norm_cta)>48 OR norm_cta ~ '[[:cntrl:]]' OR
   p_tone NOT IN ('accent','highlight','success','info') OR p_status NOT IN ('draft','published','archived') OR
   p_sort IS NULL OR p_sort NOT BETWEEN 0 AND 10000 THEN
  RAISE EXCEPTION 'invalid banner fields' USING ERRCODE='22023';
 END IF;
 payload:=jsonb_build_object('placement',p_placement,'title',norm_title,'subtitle',norm_sub,'ctaLabel',norm_cta,
  'destination',p_destination,'tone',p_tone,'status',p_status,'sortOrder',p_sort);
 PERFORM pg_advisory_xact_lock(hashtextextended(p_request_id::text,0));
 SELECT * INTO prior FROM content.banner_creations WHERE request_id=p_request_id;
 IF FOUND THEN
  IF prior.actor<>p_subject OR prior.payload<>payload THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO row_out FROM content.banners WHERE id=prior.banner_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'banner creation receipt lost its row' USING ERRCODE='XX001'; END IF;
  RETURN jsonb_build_object('outcome','replayed','banner',content.banner_json(row_out));
 END IF;
 destination_store:=CASE WHEN p_destination ? 'storeId' THEN (p_destination->>'storeId')::bigint END;
 destination_offer:=CASE WHEN p_destination ? 'offerId' THEN (p_destination->>'offerId')::bigint END;
 IF p_status='published' AND p_destination->>'kind'='store' AND NOT EXISTS(
    SELECT FROM merchants.discoverable_stores s WHERE s.id=destination_store) THEN RETURN '409'::jsonb; END IF;
 IF p_status='published' AND p_destination->>'kind'='reservation_offer' AND
    NOT reservations.public_banner_offer_eligible(destination_store,destination_offer) THEN RETURN '409'::jsonb; END IF;
 INSERT INTO content.banners(title,subtitle,cta_label,placement,destination_kind,destination_store_id,destination_offer_id,tone,status,sort_order)
 VALUES(norm_title,norm_sub,norm_cta,p_placement,p_destination->>'kind',destination_store,destination_offer,p_tone,p_status,p_sort)
 RETURNING * INTO row_out;
 INSERT INTO content.banner_creations(request_id,actor,payload,banner_id) VALUES(p_request_id,p_subject,payload,row_out.id);
 RETURN jsonb_build_object('outcome','created','banner',content.banner_json(row_out));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_create_banner(p_subject uuid, p_request_id uuid, p_placement text, p_title text, p_subtitle text, p_cta text, p_destination jsonb, p_tone text, p_status text, p_sort integer) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_create_banner(p_subject uuid, p_request_id uuid, p_placement text, p_title text, p_subtitle text, p_cta text, p_destination jsonb, p_tone text, p_status text, p_sort integer) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.operator_update_banner(target_id bigint, expected_revision bigint, p_placement text, p_title text, p_subtitle text, p_cta text, p_destination jsonb, p_tone text, p_status text, p_sort integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
 norm_title text:=btrim(coalesce(p_title,'')); norm_sub text:=btrim(coalesce(p_subtitle,''));
 norm_cta text:=btrim(coalesce(p_cta,'')); existing content.banners%ROWTYPE;
 destination_store bigint; destination_offer bigint;
BEGIN
 SELECT * INTO existing FROM content.banners WHERE id=target_id FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF expected_revision IS NULL OR existing.revision<>expected_revision THEN
  RAISE EXCEPTION 'banner revision conflict' USING ERRCODE='40001';
 END IF;
 IF p_placement NOT IN ('discovery','discovery_offers','reservations') OR NOT content.valid_banner_destination(p_placement,p_destination) OR
   char_length(norm_title) NOT BETWEEN 1 AND 120 OR norm_title ~ '[[:cntrl:]]' OR
   char_length(norm_sub)>240 OR norm_sub ~ '[[:cntrl:]]' OR char_length(norm_cta)>48 OR norm_cta ~ '[[:cntrl:]]' OR
   p_tone NOT IN ('accent','highlight','success','info') OR p_status NOT IN ('draft','published','archived') OR
   p_sort IS NULL OR p_sort NOT BETWEEN 0 AND 10000 THEN
  RAISE EXCEPTION 'invalid banner fields' USING ERRCODE='22023';
 END IF;
 destination_store:=CASE WHEN p_destination ? 'storeId' THEN (p_destination->>'storeId')::bigint END;
 destination_offer:=CASE WHEN p_destination ? 'offerId' THEN (p_destination->>'offerId')::bigint END;
 IF p_status='published' AND p_destination->>'kind'='store' AND NOT EXISTS(
    SELECT FROM merchants.discoverable_stores s WHERE s.id=destination_store) THEN RETURN '409'::jsonb; END IF;
 IF p_status='published' AND p_destination->>'kind'='reservation_offer' AND
    NOT reservations.public_banner_offer_eligible(destination_store,destination_offer) THEN RETURN '409'::jsonb; END IF;
 UPDATE content.banners SET title=norm_title,subtitle=norm_sub,cta_label=norm_cta,placement=p_placement,
  destination_kind=p_destination->>'kind',destination_store_id=destination_store,destination_offer_id=destination_offer,
  tone=p_tone,status=p_status,sort_order=p_sort,revision=revision+1,updated_at=clock_timestamp()
 WHERE id=target_id RETURNING * INTO existing;
 RETURN jsonb_build_object('outcome','updated','banner',content.banner_json(existing));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_update_banner(target_id bigint, expected_revision bigint, p_placement text, p_title text, p_subtitle text, p_cta text, p_destination jsonb, p_tone text, p_status text, p_sort integer) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_update_banner(target_id bigint, expected_revision bigint, p_placement text, p_title text, p_subtitle text, p_cta text, p_destination jsonb, p_tone text, p_status text, p_sort integer) TO scope_runtime;

-- +goose Down
-- The development migration stream is rebuilt from source when needed.
