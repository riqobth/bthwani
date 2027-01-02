-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION finance.merchant_pickup_commission_balances(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE merchant bigint; result jsonb;
BEGIN
 SELECT m.id INTO merchant FROM merchants.merchants m
 JOIN identity.identity_links l ON l.person_id=m.person_id
 WHERE l.provider_subject=subject AND m.state='active';
 IF NOT FOUND THEN RETURN NULL; END IF;
 WITH collected AS (
  SELECT currency,sum(commission_minor::numeric) AS amount FROM finance.store_pickup_cash_receipts
  WHERE merchant_id=merchant GROUP BY currency
 ), paid AS (
  SELECT currency,sum(amount_minor::numeric) AS amount FROM finance.pickup_commission_remittances
  WHERE merchant_id=merchant GROUP BY currency
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('currency',c.currency,
  'outstandingMinor',c.amount-coalesce(p.amount,0),
  'availableMinor',coalesce(a.balance_minor,0)) ORDER BY c.currency),'[]'::jsonb)
 INTO result FROM collected c LEFT JOIN paid p USING(currency)
 LEFT JOIN finance.accounts a ON a.owner_type='merchant' AND a.owner_id=merchant
  AND a.account_kind='available' AND a.currency=c.currency;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_pickup_commission_balances(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_pickup_commission_balances(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.remit_owned_pickup_commission(subject uuid,curr text,amount bigint,request_key uuid)
 RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE merchant bigint;
BEGIN
 SELECT m.id INTO merchant FROM merchants.merchants m
 JOIN identity.identity_links l ON l.person_id=m.person_id
 WHERE l.provider_subject=subject AND m.state='active';
 IF NOT FOUND THEN RETURN 0; END IF;
 RETURN finance.remit_pickup_commission(subject,merchant,curr,amount,request_key);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.remit_owned_pickup_commission(subject uuid,curr text,amount bigint,request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.remit_owned_pickup_commission(subject uuid,curr text,amount bigint,request_key uuid) TO scope_runtime;
