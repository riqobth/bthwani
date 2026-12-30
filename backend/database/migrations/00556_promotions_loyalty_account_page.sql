-- +goose Up
-- Read all of the current Customer's scoped balances, including stopped programs.
-- +goose StatementBegin
CREATE FUNCTION promotions.read_my_loyalty_accounts(subject uuid, before_account bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 actor:=promotions.require_loyalty_person(subject,NULL);
 IF before_account IS NOT NULL AND before_account NOT BETWEEN 1 AND 9007199254740991 THEN
  RAISE EXCEPTION 'invalid account cursor' USING ERRCODE='22023';
 END IF;
 WITH page AS (
  SELECT a AS account,a.id,row_number() OVER(ORDER BY a.id DESC) AS position
  FROM promotions.loyalty_accounts a
  WHERE a.person_id=actor AND (before_account IS NULL OR a.id<before_account)
  ORDER BY a.id DESC LIMIT 101
 )
 SELECT jsonb_build_object(
  'accounts',coalesce(jsonb_agg(promotions.loyalty_account_json(account) ORDER BY id DESC)
    FILTER(WHERE position<=100),'[]'::jsonb),
  'nextBeforeId',CASE WHEN count(*)>100 THEN max(id) FILTER(WHERE position=100) ELSE NULL END
 ) INTO result FROM page;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.read_my_loyalty_accounts(subject uuid, before_account bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.read_my_loyalty_accounts(subject uuid, before_account bigint) TO scope_runtime;
