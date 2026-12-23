-- +goose Up
ALTER TABLE content.banners
 ADD COLUMN starts_at timestamptz,
 ADD COLUMN ends_at timestamptz,
 ADD CONSTRAINT banner_window_valid CHECK (starts_at IS NULL OR ends_at IS NULL OR starts_at < ends_at);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.banner_json(b content.banners)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',b.id,'title',b.title,'subtitle',b.subtitle,
  'ctaLabel',b.cta_label,'targetRoute',b.target_route,'tone',b.tone,'status',b.status,
  'sortOrder',b.sort_order,'revision',b.revision,'createdAt',b.created_at,'updatedAt',b.updated_at,
  'startsAt',b.starts_at,'endsAt',b.ends_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION content.list_published_banners()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce((SELECT jsonb_agg(content.banner_json(sub) ORDER BY sub.sort_order,sub.id DESC)
  FROM (SELECT b.* FROM content.banners b WHERE b.status='published'
   AND (b.starts_at IS NULL OR b.starts_at<=statement_timestamp())
   AND (b.ends_at IS NULL OR b.ends_at>statement_timestamp())
   AND (b.target_route !~ '^store:' OR EXISTS (
    SELECT FROM merchants.published_stores s WHERE b.target_route='store:'||s.id::text))
   ORDER BY b.sort_order,b.id DESC LIMIT 12) sub),'[]'::jsonb);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION content.schedule_operator_banner(target bigint, expected bigint, starts timestamptz, ends timestamptz)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION content.schedule_operator_banner(bigint,bigint,timestamptz,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION content.schedule_operator_banner(bigint,bigint,timestamptz,timestamptz) TO scope_runtime;

-- +goose Down
-- Publication history is preserved through forward recovery.
