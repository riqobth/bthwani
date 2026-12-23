-- +goose Up
-- Exact price in minor currency units for a quantity of grams, millilitres or millimetres.
-- The rate is per kilogram, litre or metre. No implicit rounding is permitted.
-- +goose StatementBegin
CREATE FUNCTION catalog.measured_price_minor(rate_minor bigint,base_amount bigint)
RETURNS bigint LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog AS $$
 SELECT CASE WHEN rate_minor BETWEEN 0 AND 9007199254740991
  AND base_amount BETWEEN 0 AND 9007199254740991
  AND mod(rate_minor::numeric*base_amount,1000)=0
  AND rate_minor::numeric*base_amount/1000 BETWEEN 0 AND 9007199254740991
 THEN (rate_minor::numeric*base_amount/1000)::bigint END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.measured_price_minor(bigint,bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.create_measured_shared_offer(subject uuid,target_store bigint,variant bigint,
 request_key uuid,unit text,price bigint,currency text,quantity integer,available boolean,
 kind text,base_amount bigint,available_base bigint,rate_minor bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE merchant bigint; prior record; result jsonb; stock uuid; suffix text;
BEGIN
 IF kind IS NULL OR kind NOT IN ('mass','volume','length')
 OR base_amount IS NULL OR base_amount NOT BETWEEN 1 AND 9007199254740991
 OR available_base IS NULL OR available_base NOT BETWEEN 0 AND 9007199254740991
 OR rate_minor IS NULL OR rate_minor NOT BETWEEN 0 AND 9007199254740991
 THEN RETURN '400'::jsonb; END IF;
 suffix:=CASE kind WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' ELSE 'مم' END;
 IF unit IS DISTINCT FROM ('عبوة '||base_amount::text||' '||suffix)
 OR available_base % base_amount<>0 OR available_base/base_amount>2147483647
 OR catalog.measured_price_minor(rate_minor,base_amount) IS NULL
 OR quantity IS DISTINCT FROM (available_base/base_amount)::bigint
 OR price IS DISTINCT FROM catalog.measured_price_minor(rate_minor,base_amount)
 THEN RETURN '400'::jsonb; END IF;
 -- Match the existing creator's lock order and authorization.
 SELECT m.id INTO merchant FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT i.stock_id,f.kind,f.base_amount INTO prior FROM catalog.store_items i
 LEFT JOIN inventory.fixed_sale_packs f ON f.stock_id=i.stock_id
 WHERE i.request_id=request_key AND i.store_id=target_store;
 IF FOUND AND (prior.kind IS DISTINCT FROM kind OR prior.base_amount IS DISTINCT FROM base_amount)
 THEN RETURN '409'::jsonb; END IF;
 result:=catalog.create_shared_catalogue_offer(subject,target_store,variant,request_key,unit,price,currency,quantity,available);
 IF jsonb_typeof(result)='object' AND prior.stock_id IS NULL THEN
  SELECT stock_id INTO STRICT stock FROM catalog.store_items WHERE id=(result->>'itemId')::bigint AND store_id=target_store;
  INSERT INTO inventory.fixed_sale_packs(stock_id,kind,base_amount) VALUES(stock,kind,base_amount);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose Down
-- Preserve exact measurement and existing offer identities during forward recovery.
