-- +goose Up
CREATE TABLE promotions.campaigns (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    store_id bigint NOT NULL REFERENCES merchants.stores(id),
    coupon_id bigint NOT NULL UNIQUE REFERENCES promotions.coupons(id),
    title text NOT NULL CHECK (title=btrim(title) AND char_length(title) BETWEEN 1 AND 80 AND title !~ '[[:cntrl:]]'),
    starts_at timestamptz NOT NULL,
    ends_at timestamptz NOT NULL CHECK (ends_at>starts_at),
    enabled boolean NOT NULL DEFAULT true,
    platform_opt_in boolean NOT NULL DEFAULT false,
    featured boolean NOT NULL DEFAULT false CHECK (NOT featured OR platform_opt_in),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision>=1),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON promotions.campaigns FROM PUBLIC,scope_runtime;
REVOKE ALL ON SEQUENCE promotions.campaigns_id_seq FROM PUBLIC,scope_runtime;
CREATE INDEX campaigns_store_idx ON promotions.campaigns(store_id,id DESC);

-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_json(c promotions.campaigns)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object('id',c.id,'storeId',c.store_id,'couponId',c.coupon_id,
        'title',c.title,'startsAt',c.starts_at,'endsAt',c.ends_at,'enabled',c.enabled,
        'platformOptIn',c.platform_opt_in,'featured',c.featured,'revision',c.revision);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_json(promotions.campaigns) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.store_campaigns(subject uuid,target_store bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT CASE WHEN promotions.owns_store(subject,target_store) THEN coalesce((
        SELECT jsonb_agg(promotions.campaign_json(c) ORDER BY c.id DESC)
        FROM promotions.campaigns c WHERE c.store_id=target_store
    ),'[]'::jsonb) ELSE NULL END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.store_campaigns(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.store_campaigns(uuid,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.create_campaign(subject uuid,target_store bigint,target_coupon bigint,
    campaign_title text,starts timestamptz,ends timestamptz,opt_in boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE c promotions.campaigns;
BEGIN
    IF NOT promotions.owns_store(subject,target_store) THEN RETURN NULL; END IF;
    IF campaign_title IS NULL OR char_length(btrim(campaign_title)) NOT BETWEEN 1 AND 80
       OR btrim(campaign_title) ~ '[[:cntrl:]]' OR starts IS NULL OR ends IS NULL OR ends<=starts THEN
        RAISE EXCEPTION 'invalid campaign' USING ERRCODE='22023';
    END IF;
    PERFORM 1 FROM promotions.coupons WHERE id=target_coupon AND store_id=target_store FOR SHARE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    INSERT INTO promotions.campaigns(store_id,coupon_id,title,starts_at,ends_at,platform_opt_in)
    VALUES(target_store,target_coupon,btrim(campaign_title),starts,ends,coalesce(opt_in,false))
    RETURNING * INTO c;
    RETURN promotions.campaign_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.create_campaign(uuid,bigint,bigint,text,timestamptz,timestamptz,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.create_campaign(uuid,bigint,bigint,text,timestamptz,timestamptz,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.update_store_campaign(subject uuid,target_store bigint,target bigint,
    expected bigint,is_enabled boolean,opt_in boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION promotions.update_store_campaign(uuid,bigint,bigint,bigint,boolean,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.update_store_campaign(uuid,bigint,bigint,bigint,boolean,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.operator_campaigns()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(promotions.campaign_json(c)||jsonb_build_object('storeName',s.name)
        ORDER BY c.id DESC),'[]'::jsonb)
    FROM promotions.campaigns c JOIN merchants.stores s ON s.id=c.store_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.operator_campaigns() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.operator_campaigns() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.feature_campaign(subject uuid,target bigint,expected bigint,is_featured boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION promotions.feature_campaign(uuid,bigint,bigint,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.feature_campaign(uuid,bigint,bigint,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.featured_campaigns()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'storeId',x.store_id,'storeName',x.name,
        'title',x.title,'code',x.code) ORDER BY x.id DESC),'[]'::jsonb)
    FROM (
        SELECT c.id,c.store_id,s.name,c.title,k.code
        FROM promotions.campaigns c JOIN merchants.published_stores s ON s.id=c.store_id
        JOIN promotions.coupons k ON k.id=c.coupon_id AND k.store_id=c.store_id
        WHERE c.enabled AND c.platform_opt_in AND c.featured AND c.starts_at<=statement_timestamp()
          AND c.ends_at>statement_timestamp() AND k.active
          AND (k.starts_at IS NULL OR k.starts_at<=statement_timestamp())
          AND (k.expires_at IS NULL OR k.expires_at>statement_timestamp())
          AND (k.max_redemptions IS NULL OR k.redeemed_count<k.max_redemptions)
        ORDER BY c.id DESC LIMIT 12
    ) x;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.featured_campaigns() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.featured_campaigns() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.public_store_campaigns(target_store bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'storeId',x.store_id,'storeName',x.name,
        'title',x.title,'code',x.code) ORDER BY x.id DESC),'[]'::jsonb)
    FROM (
        SELECT c.id,c.store_id,s.name,c.title,k.code
        FROM promotions.campaigns c JOIN merchants.direct_stores s ON s.id=c.store_id
        JOIN promotions.coupons k ON k.id=c.coupon_id AND k.store_id=c.store_id
        WHERE c.store_id=target_store AND c.enabled AND c.starts_at<=statement_timestamp()
          AND c.ends_at>statement_timestamp() AND k.active
          AND (k.starts_at IS NULL OR k.starts_at<=statement_timestamp())
          AND (k.expires_at IS NULL OR k.expires_at>statement_timestamp())
          AND (k.max_redemptions IS NULL OR k.redeemed_count<k.max_redemptions)
        ORDER BY c.id DESC LIMIT 12
    ) x;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.public_store_campaigns(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.public_store_campaigns(bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_results_data(target_store bigint,days integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog AS $$
DECLARE until_ts timestamptz:=statement_timestamp(); from_ts timestamptz; result jsonb;
BEGIN
    IF days IS NULL OR days NOT IN (7,30) THEN RAISE EXCEPTION 'invalid period' USING ERRCODE='22023'; END IF;
    from_ts:=until_ts-make_interval(hours=>days*24);
    SELECT jsonb_build_object('from',from_ts,'until',until_ts,'days',days,'rows',coalesce((
        SELECT jsonb_agg(jsonb_build_object('campaignId',r.id,'currency',r.currency,
            'completedOrders',r.orders,'salesMinor',r.sales,'discountMinor',r.discount) ORDER BY r.id,r.currency)
        FROM (
            SELECT c.id,o.currency,count(*) orders,sum(o.total_minor)::bigint sales,
                sum(d.discount_minor)::bigint discount
            FROM promotions.campaigns c JOIN promotions.order_redemptions d ON d.coupon_id=c.coupon_id
            JOIN commerce.orders o ON o.id=d.order_id AND o.store_id=c.store_id
            WHERE (target_store IS NULL OR c.store_id=target_store) AND o.status='completed' AND d.released_at IS NULL
              AND o.created_at>=from_ts AND o.created_at<until_ts
            GROUP BY c.id,o.currency
        ) r
    ),'[]'::jsonb)) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_results_data(bigint,integer) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_results(subject uuid,target_store bigint,days integer)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT CASE WHEN target_store IS NOT NULL AND promotions.owns_store(subject,target_store)
        THEN promotions.campaign_results_data(target_store,days) ELSE NULL END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_results(uuid,bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.campaign_results(uuid,bigint,integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.operator_campaign_results(subject uuid,days integer)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT CASE WHEN EXISTS (
        SELECT 1 FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
        WHERE l.provider_subject=subject AND o.state='active'
    ) THEN promotions.campaign_results_data(NULL,days) ELSE NULL END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.operator_campaign_results(uuid,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION promotions.operator_campaign_results(uuid,integer) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves campaign and consent history.
