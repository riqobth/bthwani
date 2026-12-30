-- +goose Up
-- The local plan amounts and minimums use the same explicit currency as the synthetic market.
ALTER TABLE promotions.synthetic_delivery_plan_versions
 ADD COLUMN currency text NOT NULL DEFAULT 'YER' CHECK(currency='YER');
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.synthetic_delivery_plan(k text, rev integer, operator_view boolean) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',p.plan_key,'name',p.label,'currency',p.currency,'price',p.price,'deliveries',p.deliveries,
 'days',p.days,'minimum',p.minimum,'published',p.published,'revision',p.revision,
 'storeIds',coalesce((SELECT jsonb_agg(s.store_id::text ORDER BY s.store_id)
 FROM promotions.synthetic_delivery_plan_stores s WHERE s.plan_key=p.plan_key AND s.revision=p.revision),'[]'::jsonb))
 || CASE WHEN operator_view THEN jsonb_build_object('fee',p.fee,'cost',p.cost) ELSE '{}'::jsonb END
 FROM promotions.synthetic_delivery_plan_versions p WHERE p.plan_key=k
 AND p.revision=coalesce(rev,(SELECT max(x.revision) FROM promotions.synthetic_delivery_plan_versions x WHERE x.plan_key=k));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.synthetic_delivery_plan(k text, rev integer, operator_view boolean) FROM PUBLIC;
