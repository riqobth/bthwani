-- +goose Up
-- Informational detail projection. Checkout continues to use store_schedule_open.
-- +goose StatementBegin
CREATE FUNCTION merchants.next_store_opening(target bigint, instant timestamptz)
RETURNS timestamptz LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE schedule jsonb; candidate timestamptz;
BEGIN
 SELECT a.weekly_hours INTO schedule
 FROM merchants.store_availability a JOIN merchants.direct_stores s ON s.id=a.store_id
 WHERE a.store_id=target AND a.accepting_orders AND a.schedule_enabled;
 IF NOT FOUND OR instant IS NULL OR merchants.store_schedule_open(target,instant) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(schedule) d WHERE jsonb_array_length(d)>0) THEN RETURN NULL; END IF;
 -- At most 366 saved closure dates plus one weekly cycle. Midnight also
 -- covers an overnight period that resumes after a closure.
 FOR candidate IN
  WITH days AS (
   SELECT (instant AT TIME ZONE 'Asia/Aden')::date+n AS day FROM generate_series(0,373) n
  ), boundaries AS (
   SELECT day::timestamp AS local_time FROM days
   UNION ALL
   SELECT day::timestamp+(p->>'opensAt')::time FROM days
   CROSS JOIN LATERAL jsonb_array_elements(schedule->extract(dow FROM day)::integer) p
  )
  SELECT DISTINCT local_time AT TIME ZONE 'Asia/Aden' FROM boundaries
  WHERE local_time > instant AT TIME ZONE 'Asia/Aden'
  ORDER BY 1
 LOOP
  IF merchants.store_schedule_open(target,candidate) THEN RETURN candidate; END IF;
 END LOOP;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.next_store_opening(bigint,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.next_store_opening(bigint,timestamptz) TO scope_runtime;

-- +goose Down
DROP FUNCTION merchants.next_store_opening(bigint,timestamptz);
