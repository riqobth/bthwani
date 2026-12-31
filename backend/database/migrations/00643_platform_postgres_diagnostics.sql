-- +goose Up
CREATE SCHEMA platform;
REVOKE ALL ON SCHEMA platform FROM PUBLIC;

-- The separately provisioned collector receives only this redacted projection.
-- Extension installation and collector grants are environment decisions.
-- +goose StatementBegin
CREATE FUNCTION platform.postgres_diagnostics() RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF to_regclass('public.pg_stat_statements') IS NULL
  OR to_regclass('public.pg_stat_statements_info') IS NULL THEN RETURN NULL; END IF;
 WITH families AS (
   SELECT CASE
    WHEN position('commerce.' in query)>0 THEN 'commerce'
    WHEN position('finance.' in query)>0 OR position('accounting.' in query)>0 THEN 'finance'
    WHEN position('catalog.' in query)>0 OR position('merchants.' in query)>0 THEN 'catalog'
    WHEN position('mobility.' in query)>0 OR position('fulfillment.' in query)>0 OR position('logistics.' in query)>0 THEN 'transport'
    WHEN position('identity.' in query)>0 THEN 'identity'
    ELSE 'other' END AS family,
    calls, total_exec_time
   FROM public.pg_stat_statements
   WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
    AND userid=(SELECT oid FROM pg_roles WHERE rolname='scope_runtime') AND toplevel
  ), totals AS (
   SELECT family,sum(calls)::bigint AS calls,sum(total_exec_time)::double precision AS millis
   FROM families GROUP BY family
  ), waits AS (
   SELECT CASE WHEN wait_event_type IN ('Lock','IO','LWLock','Client','Timeout')
    THEN wait_event_type ELSE 'Other' END AS category,count(*)::bigint AS connections
   FROM pg_stat_activity WHERE datname=current_database() AND usename='scope_runtime'
    AND state='active' AND wait_event_type IS NOT NULL GROUP BY 1
  )
  SELECT jsonb_build_object(
   'reset', (SELECT stats_reset FROM public.pg_stat_statements_info),
   'dealloc', (SELECT dealloc FROM public.pg_stat_statements_info),
   'families', coalesce((SELECT jsonb_agg(jsonb_build_object('family',family,'calls',calls,'millis',millis))
     FROM totals),'[]'::jsonb),
   'waits', coalesce((SELECT jsonb_agg(jsonb_build_object('category',category,'connections',connections))
     FROM waits),'[]'::jsonb))
 INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION platform.postgres_diagnostics() FROM PUBLIC;
