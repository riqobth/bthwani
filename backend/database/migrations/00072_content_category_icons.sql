-- +goose Up
SET LOCAL check_function_bodies = off;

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
