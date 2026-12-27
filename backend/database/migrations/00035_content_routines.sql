-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION content.banner_json(b content.banners) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',b.id,'title',b.title,'subtitle',b.subtitle,
  'ctaLabel',b.cta_label,'targetRoute',b.target_route,'tone',b.tone,'status',b.status,
  'sortOrder',b.sort_order,'revision',b.revision,'createdAt',b.created_at,'updatedAt',b.updated_at,
  'startsAt',b.starts_at,'endsAt',b.ends_at,'image',(
   SELECT CASE WHEN h.digest='' THEN NULL ELSE jsonb_build_object('digest',h.digest,'alt',h.alt) END
   FROM content.banner_image_history h WHERE h.banner_id=b.id ORDER BY h.banner_revision DESC LIMIT 1));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.banner_json(b content.banners) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION content.eligible_published_banners() RETURNS SETOF content.banners
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT b.* FROM content.banners b WHERE b.status='published'
  AND (b.starts_at IS NULL OR b.starts_at<=statement_timestamp())
  AND (b.ends_at IS NULL OR b.ends_at>statement_timestamp())
  AND (b.target_route !~ '^store:' OR EXISTS (
   SELECT FROM merchants.published_stores s WHERE b.target_route='store:'||s.id::text));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.eligible_published_banners() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION content.list_category_icons(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT content.lock_category_icon_operator(subject) THEN RETURN NULL; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('digest',digest,'label',label,'rightsReference',rights_reference)
  ORDER BY created_at DESC,digest) FROM content.category_icons),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.list_category_icons(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION content.list_category_icons(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.list_published_banners() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce((SELECT jsonb_agg(content.banner_json(sub) ORDER BY sub.sort_order,sub.id DESC)
  FROM (SELECT * FROM content.eligible_published_banners() ORDER BY sort_order,id DESC LIMIT 12) sub),'[]'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.list_published_banners() FROM PUBLIC;
GRANT ALL ON FUNCTION content.list_published_banners() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.lock_category_icon_operator(subject uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM 1 FROM operators.operators o JOIN identity.identity_links l ON l.person_id=o.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF o,l;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.lock_category_icon_operator(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION content.move_operator_banner(target bigint, expected bigint, neighbor bigint, neighbor_expected bigint, direction text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE ids bigint[]; position integer; destination integer; n integer; temporary bigint; step integer; target_sort integer; neighbor_sort integer;
BEGIN
 IF direction NOT IN ('up','down') OR direction IS NULL OR expected IS NULL OR neighbor_expected IS NULL
  OR expected<1 OR neighbor_expected<1 OR target IS NULL OR neighbor IS NULL OR target=neighbor THEN
  RAISE EXCEPTION 'invalid move' USING ERRCODE='22023';
 END IF;
 LOCK TABLE content.banners IN EXCLUSIVE MODE;
 SELECT array_agg(id ORDER BY sort_order,id DESC) INTO ids FROM content.banners;
 n:=coalesce(array_length(ids,1),0);
 position:=array_position(ids,target);
 IF position IS NULL THEN RETURN NULL; END IF;
 destination:=position+CASE direction WHEN 'up' THEN -1 ELSE 1 END;
 IF destination<1 OR destination>n OR ids[destination] IS DISTINCT FROM neighbor
  OR NOT EXISTS(SELECT FROM content.banners WHERE id=target AND revision=expected)
  OR NOT EXISTS(SELECT FROM content.banners WHERE id=neighbor AND revision=neighbor_expected) THEN
  RAISE EXCEPTION 'banner order changed' USING ERRCODE='40001';
 END IF;
 IF n>10001 THEN RAISE EXCEPTION 'too many banners to order' USING ERRCODE='22023'; END IF;
 SELECT sort_order INTO target_sort FROM content.banners WHERE id=target;
 SELECT sort_order INTO neighbor_sort FROM content.banners WHERE id=neighbor;
 IF target_sort<>neighbor_sort
  AND (SELECT count(*) FROM content.banners WHERE sort_order=target_sort)=1
  AND (SELECT count(*) FROM content.banners WHERE sort_order=neighbor_sort)=1 THEN
  UPDATE content.banners SET sort_order=CASE id WHEN target THEN neighbor_sort ELSE target_sort END,
   revision=revision+1,updated_at=clock_timestamp() WHERE id IN (target,neighbor);
 ELSE
  -- Equal values cannot be swapped. Normalize the complete order to distinct
  -- bounded values while preserving every other banner's relative position.
  temporary:=ids[position]; ids[position]:=ids[destination]; ids[destination]:=temporary;
  step:=least(10,10000/greatest(n-1,1));
  UPDATE content.banners b SET sort_order=((ordered.ordinality-1)*step)::integer,
   revision=b.revision+1,updated_at=clock_timestamp()
  FROM unnest(ids) WITH ORDINALITY ordered(id,ordinality)
  WHERE b.id=ordered.id AND b.sort_order<>((ordered.ordinality-1)*step)::integer;
 END IF;
 RETURN content.operator_list_banners();
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.move_operator_banner(target bigint, expected bigint, neighbor bigint, neighbor_expected bigint, direction text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.move_operator_banner(target bigint, expected bigint, neighbor bigint, neighbor_expected bigint, direction text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_banner_image(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('digest',coalesce(h.digest,''),'alt',coalesce(h.alt,''),
  'rightsReference',coalesce(h.rights_reference,''),'base64',coalesce(replace(encode(h.image,'base64'),chr(10),''),''))
 FROM content.banners b LEFT JOIN LATERAL (
  SELECT * FROM content.banner_image_history WHERE banner_id=b.id ORDER BY banner_revision DESC LIMIT 1
 ) h ON true WHERE b.id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_banner_image(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_banner_image(target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_category_icon(subject uuid, version text) RETURNS bytea
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT content.lock_category_icon_operator(subject) THEN RETURN NULL; END IF;
 RETURN (SELECT image FROM content.category_icons WHERE digest=version);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_category_icon(subject uuid, version text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_category_icon(subject uuid, version text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_create_banner(p_title text, p_subtitle text, p_cta text, p_target text, p_tone text, p_status text, p_sort integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    norm_title text := btrim(coalesce(p_title, ''));
    norm_sub text := btrim(coalesce(p_subtitle, ''));
    norm_cta text := btrim(coalesce(p_cta, ''));
    norm_target text := btrim(coalesce(p_target, 'none'));
    norm_tone text := btrim(coalesce(p_tone, 'accent'));
    norm_status text := btrim(coalesce(p_status, 'draft'));
    row_out content.banners;
BEGIN
    IF char_length(norm_title) NOT BETWEEN 1 AND 120 OR norm_title ~ '[[:cntrl:]]'
       OR char_length(norm_sub) > 240 OR norm_sub ~ '[[:cntrl:]]'
       OR char_length(norm_cta) > 48 OR norm_cta ~ '[[:cntrl:]]'
       OR NOT (norm_target IN ('none', 'browse', 'parcels', 'rides') OR norm_target ~ '^store:[1-9][0-9]*$')
       OR norm_tone NOT IN ('accent', 'highlight', 'success', 'info')
       OR norm_status NOT IN ('draft', 'published', 'archived')
       OR p_sort IS NULL OR p_sort NOT BETWEEN 0 AND 10000 THEN
        RAISE EXCEPTION 'invalid banner fields' USING ERRCODE = '22023';
    END IF;
    INSERT INTO content.banners (title, subtitle, cta_label, target_route, tone, status, sort_order)
    VALUES (norm_title, norm_sub, norm_cta, norm_target, norm_tone, norm_status, p_sort)
    RETURNING * INTO row_out;
    RETURN content.banner_json(row_out);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_create_banner(p_title text, p_subtitle text, p_cta text, p_target text, p_tone text, p_status text, p_sort integer) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_create_banner(p_title text, p_subtitle text, p_cta text, p_target text, p_tone text, p_status text, p_sort integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_list_banners() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce((
        SELECT jsonb_agg(content.banner_json(b) ORDER BY b.sort_order ASC, b.id DESC)
        FROM content.banners b
    ), '[]'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_list_banners() FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_list_banners() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.operator_update_banner(target_id bigint, expected_revision bigint, p_title text, p_subtitle text, p_cta text, p_target text, p_tone text, p_status text, p_sort integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    norm_title text := btrim(coalesce(p_title, ''));
    norm_sub text := btrim(coalesce(p_subtitle, ''));
    norm_cta text := btrim(coalesce(p_cta, ''));
    norm_target text := btrim(coalesce(p_target, 'none'));
    norm_tone text := btrim(coalesce(p_tone, 'accent'));
    norm_status text := btrim(coalesce(p_status, 'draft'));
    existing content.banners;
BEGIN
    SELECT * INTO existing FROM content.banners WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'banner revision conflict' USING ERRCODE = '40001';
    END IF;
    IF char_length(norm_title) NOT BETWEEN 1 AND 120 OR norm_title ~ '[[:cntrl:]]'
       OR char_length(norm_sub) > 240 OR norm_sub ~ '[[:cntrl:]]'
       OR char_length(norm_cta) > 48 OR norm_cta ~ '[[:cntrl:]]'
       OR NOT (norm_target IN ('none', 'browse', 'parcels', 'rides') OR norm_target ~ '^store:[1-9][0-9]*$')
       OR norm_tone NOT IN ('accent', 'highlight', 'success', 'info')
       OR norm_status NOT IN ('draft', 'published', 'archived')
       OR p_sort IS NULL OR p_sort NOT BETWEEN 0 AND 10000 THEN
        RAISE EXCEPTION 'invalid banner fields' USING ERRCODE = '22023';
    END IF;
    UPDATE content.banners
    SET title = norm_title,
        subtitle = norm_sub,
        cta_label = norm_cta,
        target_route = norm_target,
        tone = norm_tone,
        status = norm_status,
        sort_order = p_sort,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_id
    RETURNING * INTO existing;
    RETURN content.banner_json(existing);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.operator_update_banner(target_id bigint, expected_revision bigint, p_title text, p_subtitle text, p_cta text, p_target text, p_tone text, p_status text, p_sort integer) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_update_banner(target_id bigint, expected_revision bigint, p_title text, p_subtitle text, p_cta text, p_target text, p_tone text, p_status text, p_sort integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.public_banner_image(target bigint, version text) RETURNS bytea
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT h.image FROM (
  SELECT * FROM content.banner_image_history WHERE banner_id=target ORDER BY banner_revision DESC LIMIT 1
 ) h WHERE h.digest=version AND version<>'' AND EXISTS(
  SELECT FROM content.eligible_published_banners() b WHERE b.id=target
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.public_banner_image(target bigint, version text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.public_banner_image(target bigint, version text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.public_banner_page(before_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(content.banner_json(sub) ORDER BY sub.id DESC),'[]'::jsonb)
 FROM (SELECT b.* FROM content.eligible_published_banners() b
  WHERE (before_id=0 OR b.id<before_id) AND coalesce((SELECT h.digest FROM content.banner_image_history h WHERE h.banner_id=b.id ORDER BY h.banner_revision DESC LIMIT 1),'')<>''
  ORDER BY b.id DESC LIMIT 25) sub;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.public_banner_page(before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION content.public_banner_page(before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.public_category_icon(version text) RETURNS bytea
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT i.image FROM content.category_icons i WHERE i.digest=version AND (
  EXISTS(SELECT FROM catalog.product_categories c WHERE c.active AND c.icon='image:'||version)
  OR EXISTS(SELECT FROM merchants.discovery_categories c WHERE c.active AND c.icon='image:'||version)
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.public_category_icon(version text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.public_category_icon(version text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.save_category_icon(subject uuid, image bytea, label text, rights text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE d text; existing content.category_icons%ROWTYPE;
BEGIN
 IF NOT content.lock_category_icon_operator(subject) THEN RETURN NULL; END IF;
 IF image IS NULL OR octet_length(image) NOT BETWEEN 16 AND 1100000
  OR substring(image from 1 for 8)<>decode('89504e470d0a1a0a','hex')
  OR label IS NULL OR char_length(label) NOT BETWEEN 1 AND 80 OR label<>btrim(label) OR label ~ '[[:cntrl:]]'
  OR rights IS NULL OR char_length(rights) NOT BETWEEN 1 AND 240 OR rights<>btrim(rights) OR rights ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 d:=encode(sha256(image),'hex');
 PERFORM pg_advisory_xact_lock(hashtextextended('content.category-icons',0));
 SELECT * INTO existing FROM content.category_icons WHERE digest=d;
 IF FOUND THEN
  IF existing.label<>label OR existing.rights_reference<>rights THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF (SELECT count(*) FROM content.category_icons)>=1000 THEN RETURN '409'::jsonb; END IF;
  INSERT INTO content.category_icons(digest,image,label,rights_reference,actor) VALUES(d,image,label,rights,subject);
 END IF;
 RETURN jsonb_build_object('digest',d,'label',label,'rightsReference',rights);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.save_category_icon(subject uuid, image bytea, label text, rights text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.save_category_icon(subject uuid, image bytea, label text, rights text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.schedule_operator_banner(target bigint, expected bigint, starts timestamp with time zone, ends timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE b content.banners;
BEGIN
 IF expected IS NULL OR expected<1 OR (starts IS NOT NULL AND ends IS NOT NULL AND starts>=ends)
  OR (starts IS NOT NULL AND NOT isfinite(starts)) OR (ends IS NOT NULL AND NOT isfinite(ends)) THEN
  RAISE EXCEPTION 'invalid banner window' USING ERRCODE='22023';
 END IF;
 SELECT * INTO b FROM content.banners WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF b.revision<>expected THEN RAISE EXCEPTION 'banner revision conflict' USING ERRCODE='40001'; END IF;
 UPDATE content.banners SET starts_at=starts,ends_at=ends,revision=revision+1,updated_at=clock_timestamp()
 WHERE id=target RETURNING * INTO b;
 RETURN content.banner_json(b);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.schedule_operator_banner(target bigint, expected bigint, starts timestamp with time zone, ends timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION content.schedule_operator_banner(target bigint, expected bigint, starts timestamp with time zone, ends timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.set_operator_banner_image(target bigint, expected bigint, image bytea, alt text, rights text, actor uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION content.set_operator_banner_image(target bigint, expected bigint, image bytea, alt text, rights text, actor uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION content.set_operator_banner_image(target bigint, expected bigint, image bytea, alt text, rights text, actor uuid) TO scope_runtime;
