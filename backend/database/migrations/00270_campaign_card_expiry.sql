-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.featured_campaigns()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'storeId',x.store_id,'storeName',x.store_name,
  'title',x.title,'code',x.code,'endsAt',x.ends_at) ORDER BY x.id DESC),'[]'::jsonb)
 FROM (SELECT * FROM promotions.public_campaigns WHERE marketplace ORDER BY id DESC LIMIT 12) x;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.public_store_campaigns(target_store bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'storeId',x.store_id,'storeName',x.store_name,
  'title',x.title,'code',x.code,'endsAt',x.ends_at) ORDER BY x.id DESC),'[]'::jsonb)
 FROM (SELECT * FROM promotions.public_campaigns WHERE store_id=target_store ORDER BY id DESC LIMIT 12) x;
$$;
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.featured_campaigns()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'storeId',x.store_id,'storeName',x.store_name,
  'title',x.title,'code',x.code) ORDER BY x.id DESC),'[]'::jsonb)
 FROM (SELECT * FROM promotions.public_campaigns WHERE marketplace ORDER BY id DESC LIMIT 12) x;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.public_store_campaigns(target_store bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'storeId',x.store_id,'storeName',x.store_name,
  'title',x.title,'code',x.code) ORDER BY x.id DESC),'[]'::jsonb)
 FROM (SELECT * FROM promotions.public_campaigns WHERE store_id=target_store ORDER BY id DESC LIMIT 12) x;
$$;
-- +goose StatementEnd
