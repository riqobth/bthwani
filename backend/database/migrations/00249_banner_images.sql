-- +goose Up
CREATE TABLE content.banner_image_history (
 banner_id bigint NOT NULL REFERENCES content.banners(id),
 banner_revision bigint NOT NULL,
 image bytea NOT NULL,
 digest text NOT NULL,
 alt text NOT NULL,
 rights_reference text NOT NULL,
 actor uuid NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(banner_id,banner_revision),
 CHECK ((octet_length(image)=0 AND digest='' AND alt='' AND rights_reference='') OR
  (octet_length(image) BETWEEN 16 AND 2097152 AND substring(image from 1 for 3)=decode('ffd8ff','hex')
   AND digest=encode(sha256(image),'hex') AND char_length(alt) BETWEEN 1 AND 240
   AND alt=btrim(alt) AND alt !~ '[[:cntrl:]]' AND char_length(rights_reference) BETWEEN 1 AND 240
   AND rights_reference=btrim(rights_reference) AND rights_reference !~ '[[:cntrl:]]'))
);
REVOKE ALL ON content.banner_image_history FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.banner_json(b content.banners)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',b.id,'title',b.title,'subtitle',b.subtitle,
  'ctaLabel',b.cta_label,'targetRoute',b.target_route,'tone',b.tone,'status',b.status,
  'sortOrder',b.sort_order,'revision',b.revision,'createdAt',b.created_at,'updatedAt',b.updated_at,
  'startsAt',b.starts_at,'endsAt',b.ends_at,'image',(
   SELECT CASE WHEN h.digest='' THEN NULL ELSE jsonb_build_object('digest',h.digest,'alt',h.alt) END
   FROM content.banner_image_history h WHERE h.banner_id=b.id ORDER BY h.banner_revision DESC LIMIT 1));
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION content.operator_banner_image(target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('digest',coalesce(h.digest,''),'alt',coalesce(h.alt,''),
  'rightsReference',coalesce(h.rights_reference,''),'base64',coalesce(replace(encode(h.image,'base64'),chr(10),''),''))
 FROM content.banners b LEFT JOIN LATERAL (
  SELECT * FROM content.banner_image_history WHERE banner_id=b.id ORDER BY banner_revision DESC LIMIT 1
 ) h ON true WHERE b.id=target;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION content.set_operator_banner_image(target bigint, expected bigint, image bytea, alt text, rights text, actor uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE b content.banners; d text;
BEGIN
 IF expected IS NULL OR expected<1 OR actor IS NULL OR image IS NULL THEN
  RAISE EXCEPTION 'invalid image request' USING ERRCODE='22023';
 END IF;
 SELECT * INTO b FROM content.banners WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF b.revision<>expected OR b.status<>'draft' THEN
  RAISE EXCEPTION 'banner must be current draft' USING ERRCODE='40001';
 END IF;
 d:=CASE WHEN octet_length(image)=0 THEN '' ELSE encode(sha256(image),'hex') END;
 IF (octet_length(image)=0 AND (alt<>'' OR rights<>'')) OR
  (octet_length(image)>0 AND (octet_length(image) NOT BETWEEN 16 AND 2097152
   OR substring(image from 1 for 3)<>decode('ffd8ff','hex') OR alt IS NULL OR rights IS NULL
   OR char_length(alt) NOT BETWEEN 1 AND 240 OR char_length(rights) NOT BETWEEN 1 AND 240
   OR alt<>btrim(alt) OR rights<>btrim(rights) OR alt ~ '[[:cntrl:]]' OR rights ~ '[[:cntrl:]]')) THEN
  RAISE EXCEPTION 'invalid image fields' USING ERRCODE='22023';
 END IF;
 UPDATE content.banners SET revision=revision+1,updated_at=clock_timestamp() WHERE id=target RETURNING * INTO b;
 INSERT INTO content.banner_image_history(banner_id,banner_revision,image,digest,alt,rights_reference,actor)
 VALUES(target,b.revision,image,d,coalesce(alt,''),coalesce(rights,''),actor);
 RETURN content.banner_json(b);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION content.public_banner_image(target bigint, version text)
RETURNS bytea LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT h.image FROM (
  SELECT * FROM content.banner_image_history WHERE banner_id=target ORDER BY banner_revision DESC LIMIT 1
 ) h WHERE h.digest=version AND version<>'' AND EXISTS(
  SELECT FROM jsonb_array_elements(content.list_published_banners()) b WHERE (b->>'id')::bigint=target
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_banner_image(bigint),content.set_operator_banner_image(bigint,bigint,bytea,text,text,uuid),
 content.public_banner_image(bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION content.operator_banner_image(bigint),content.set_operator_banner_image(bigint,bigint,bytea,text,text,uuid),
 content.public_banner_image(bigint,text) TO scope_runtime;
-- +goose Down
-- Retain image history for forward recovery.
