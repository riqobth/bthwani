-- +goose Up
-- The list uses the same payer and recipient authority as the detail read.
-- Events are loaded separately when a gift is opened.
CREATE INDEX gift_credits_payer_page_idx ON finance.gift_credits(payer_person_id,id DESC);

-- +goose StatementBegin
CREATE FUNCTION finance.read_my_gift_credits(subject uuid, before_credit bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF NOT FOUND THEN RAISE EXCEPTION 'linked identity required' USING ERRCODE='42501'; END IF;
 IF before_credit IS NOT NULL AND before_credit NOT BETWEEN 1 AND 9007199254740991 THEN
  RAISE EXCEPTION 'invalid gift cursor' USING ERRCODE='22023';
 END IF;
 WITH page AS (
  SELECT g AS credit,g.id,row_number() OVER(ORDER BY g.id DESC) AS position
  FROM finance.gift_credits g
  WHERE (g.payer_person_id=actor OR g.recipient_person_id=actor)
   AND (before_credit IS NULL OR g.id<before_credit)
  ORDER BY g.id DESC LIMIT 101
 )
 SELECT jsonb_build_object(
  'credits',coalesce(jsonb_agg(finance.gift_credit_json(credit) ORDER BY id DESC)
    FILTER(WHERE position<=100),'[]'::jsonb),
  'nextBeforeId',CASE WHEN count(*)>100 THEN max(id) FILTER(WHERE position=100) ELSE NULL END
 ) INTO result FROM page;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_my_gift_credits(subject uuid, before_credit bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_my_gift_credits(subject uuid, before_credit bigint) TO scope_runtime;
