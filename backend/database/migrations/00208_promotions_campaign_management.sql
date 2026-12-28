-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_json(c promotions.campaigns) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('id',c.id,'storeId',c.store_id,'couponId',c.coupon_id,
        'title',c.title,'startsAt',c.starts_at,'endsAt',c.ends_at,'enabled',c.enabled,
        'platformOptIn',c.platform_opt_in,'featured',c.featured,'revision',c.revision);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_json(c promotions.campaigns) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.create_campaign(subject uuid, target_store bigint, target_coupon bigint, campaign_title text, starts timestamp with time zone, ends timestamp with time zone, opt_in boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE c promotions.campaigns; k promotions.coupons;
BEGIN
    IF NOT promotions.owns_store(subject,target_store) THEN RETURN NULL; END IF;
    IF campaign_title IS NULL OR char_length(btrim(campaign_title)) NOT BETWEEN 1 AND 80
       OR btrim(campaign_title) ~ '[[:cntrl:]]' OR starts IS NULL OR ends IS NULL OR ends<=starts THEN
        RAISE EXCEPTION 'invalid campaign' USING ERRCODE='22023';
    END IF;
    SELECT * INTO k FROM promotions.coupons WHERE id=target_coupon AND store_id=target_store FOR SHARE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF NOT k.active OR k.redeemed_count>=k.max_redemptions
       OR greatest(starts,k.starts_at,clock_timestamp())>=least(ends,k.expires_at) THEN
        RAISE EXCEPTION 'no usable coupon window' USING ERRCODE='22023';
    END IF;
    INSERT INTO promotions.campaigns(store_id,coupon_id,title,starts_at,ends_at,platform_opt_in)
    VALUES(target_store,target_coupon,btrim(campaign_title),starts,ends,coalesce(opt_in,false))
    RETURNING * INTO c;
    RETURN promotions.campaign_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.create_campaign(subject uuid, target_store bigint, target_coupon bigint, campaign_title text, starts timestamp with time zone, ends timestamp with time zone, opt_in boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.create_campaign(subject uuid, target_store bigint, target_coupon bigint, campaign_title text, starts timestamp with time zone, ends timestamp with time zone, opt_in boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.feature_campaign(subject uuid, target bigint, expected bigint, is_featured boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE c promotions.campaigns;
BEGIN
    PERFORM 1 FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
    WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF l,o;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO c FROM promotions.campaigns WHERE id=target FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF expected IS NULL OR c.revision<>expected OR (is_featured AND NOT c.platform_opt_in) THEN
        RAISE EXCEPTION 'campaign conflict or consent missing' USING ERRCODE='40001';
    END IF;
    IF is_featured IS NULL THEN RAISE EXCEPTION 'invalid state' USING ERRCODE='22023'; END IF;
    UPDATE promotions.campaigns SET featured=is_featured,revision=revision+1 WHERE id=target RETURNING * INTO c;
    RETURN promotions.campaign_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.feature_campaign(subject uuid, target bigint, expected bigint, is_featured boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.feature_campaign(subject uuid, target bigint, expected bigint, is_featured boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.operator_campaigns() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(promotions.campaign_json(c)||jsonb_build_object('storeName',s.name,
        'eligibleNow',c.platform_opt_in AND EXISTS (
            SELECT FROM promotions.public_campaigns p JOIN merchants.discoverable_stores m ON m.id=p.store_id
            WHERE p.id=c.id))
        ORDER BY c.id DESC),'[]'::jsonb)
    FROM promotions.campaigns c JOIN merchants.stores s ON s.id=c.store_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.operator_campaigns() FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.operator_campaigns() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.store_campaigns(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE WHEN promotions.owns_store(subject,target_store) THEN coalesce((
        SELECT jsonb_agg(promotions.campaign_json(c) ORDER BY c.id DESC)
        FROM promotions.campaigns c WHERE c.store_id=target_store
    ),'[]'::jsonb) ELSE NULL END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.store_campaigns(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.store_campaigns(subject uuid, target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.update_store_campaign(subject uuid, target_store bigint, target bigint, expected bigint, is_enabled boolean, opt_in boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE c promotions.campaigns;
BEGIN
    IF NOT promotions.owns_store(subject,target_store) THEN RETURN NULL; END IF;
    SELECT * INTO c FROM promotions.campaigns WHERE id=target AND store_id=target_store FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF expected IS NULL OR c.revision<>expected THEN
        RAISE EXCEPTION 'campaign revision conflict' USING ERRCODE='40001';
    END IF;
    IF is_enabled IS NULL OR opt_in IS NULL THEN RAISE EXCEPTION 'invalid state' USING ERRCODE='22023'; END IF;
    UPDATE promotions.campaigns SET enabled=is_enabled,platform_opt_in=opt_in,
        featured=featured AND opt_in,revision=revision+1 WHERE id=target RETURNING * INTO c;
    RETURN promotions.campaign_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.update_store_campaign(subject uuid, target_store bigint, target bigint, expected bigint, is_enabled boolean, opt_in boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.update_store_campaign(subject uuid, target_store bigint, target bigint, expected bigint, is_enabled boolean, opt_in boolean) TO scope_runtime;
