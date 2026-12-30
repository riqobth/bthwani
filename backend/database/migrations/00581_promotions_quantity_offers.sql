-- +goose Up
ALTER TABLE promotions.order_redemptions DROP CONSTRAINT order_redemptions_discount_type_check,
 ADD CONSTRAINT order_redemptions_discount_type_check CHECK(discount_type IN ('fixed_minor','percent_bps','buy_x_get_y'));
ALTER TABLE promotions.coupons DROP CONSTRAINT coupons_discount_type_check,
 DROP CONSTRAINT coupons_check1,
 ADD CONSTRAINT coupons_discount_type_check CHECK(discount_type IN ('fixed_minor','percent_bps','buy_x_get_y')),
 ADD CONSTRAINT coupons_check1 CHECK(
  (discount_type='fixed_minor' AND currency IS NOT NULL) OR
  (discount_type IN ('percent_bps','buy_x_get_y') AND currency IS NULL AND discount_value<=10000));

CREATE TABLE promotions.quantity_coupon_terms (
 coupon_id bigint PRIMARY KEY REFERENCES promotions.coupons(id),
 buy_quantity integer NOT NULL CHECK(buy_quantity BETWEEN 1 AND 100),
 reward_quantity integer NOT NULL CHECK(reward_quantity BETWEEN 1 AND 100)
);
CREATE TABLE promotions.quantity_coupon_items (
 coupon_id bigint NOT NULL REFERENCES promotions.quantity_coupon_terms(coupon_id),
 item_id bigint NOT NULL REFERENCES catalog.store_items(id),
 qualifies boolean NOT NULL, rewards boolean NOT NULL,
 PRIMARY KEY(coupon_id,item_id), CHECK(qualifies OR rewards)
);

-- +goose StatementBegin
CREATE FUNCTION promotions.quantity_discount(c promotions.coupons,lines jsonb) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE t promotions.quantity_coupon_terms; l record; q bigint; r bigint; u bigint; groups bigint;
 remaining_q bigint; needed bigint; take bigint; unit_discount bigint; total numeric:=0;
 rewarded jsonb:='{}'; allocations jsonb:='[]'; available bigint;
BEGIN
 IF c.discount_type<>'buy_x_get_y' OR jsonb_typeof(lines) IS DISTINCT FROM 'array'
  OR jsonb_array_length(lines) NOT BETWEEN 1 AND 50 THEN RETURN NULL; END IF;
 SELECT * INTO t FROM promotions.quantity_coupon_terms WHERE coupon_id=c.id;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF EXISTS(SELECT FROM jsonb_to_recordset(lines) AS x("itemId" bigint,quantity integer,"unitPriceMinor" bigint,"identityVersion" text)
  WHERE "itemId" IS NULL OR "itemId"<1 OR quantity NOT BETWEEN 1 AND 10000 OR quantity IS NULL
   OR "unitPriceMinor" NOT BETWEEN 0 AND 9007199254740991 OR "unitPriceMinor" IS NULL
   OR "identityVersion" IS NULL OR "identityVersion" !~ '^[a-f0-9]{64}$')
 OR (SELECT count(DISTINCT x."itemId") FROM jsonb_to_recordset(lines) AS x("itemId" bigint))<>jsonb_array_length(lines)
 THEN RETURN NULL; END IF;
 SELECT coalesce(sum(x.quantity) FILTER(WHERE m.qualifies AND x."unitPriceMinor">0),0),
  coalesce(sum(x.quantity) FILTER(WHERE m.rewards AND x."unitPriceMinor">0),0),coalesce(sum(x.quantity) FILTER(WHERE x."unitPriceMinor">0),0)
 INTO q,r,u FROM jsonb_to_recordset(lines) AS x("itemId" bigint,quantity integer,"unitPriceMinor" bigint)
 JOIN promotions.quantity_coupon_items m ON m.coupon_id=c.id AND m.item_id=x."itemId";
 groups:=least(q/t.buy_quantity,r/t.reward_quantity,u/(t.buy_quantity+t.reward_quantity));
 IF groups=0 THEN RETURN jsonb_build_object('discountMinor',0,'allocations','[]'::jsonb); END IF;
 remaining_q:=q; needed:=groups*t.reward_quantity;
 FOR l IN SELECT x.*,m.qualifies FROM jsonb_to_recordset(lines)
  AS x("itemId" bigint,quantity integer,"unitPriceMinor" bigint,"identityVersion" text)
  JOIN promotions.quantity_coupon_items m ON m.coupon_id=c.id AND m.item_id=x."itemId"
  WHERE m.rewards AND x."unitPriceMinor">0 ORDER BY x."unitPriceMinor",x."itemId"
 LOOP
  take:=least(needed,l.quantity,CASE WHEN l.qualifies AND l."unitPriceMinor">0
   THEN remaining_q-groups*t.buy_quantity ELSE l.quantity END);
  IF take>0 THEN
   rewarded:=jsonb_set(rewarded,ARRAY[l."itemId"::text],to_jsonb(take));
   needed:=needed-take;
   IF l.qualifies AND l."unitPriceMinor">0 THEN remaining_q:=remaining_q-take; END IF;
  END IF;
 END LOOP;
 IF needed<>0 THEN RETURN NULL; END IF;
 needed:=groups*t.buy_quantity;
 FOR l IN SELECT x.*,m.qualifies FROM jsonb_to_recordset(lines)
  AS x("itemId" bigint,quantity integer,"unitPriceMinor" bigint,"identityVersion" text)
  JOIN promotions.quantity_coupon_items m ON m.coupon_id=c.id AND m.item_id=x."itemId"
  ORDER BY x."itemId"
 LOOP
  take:=coalesce((rewarded->>l."itemId"::text)::bigint,0);
  available:=CASE WHEN l.qualifies AND l."unitPriceMinor">0 THEN l.quantity-take ELSE 0 END;
  q:=least(needed,available); needed:=needed-q;
  unit_discount:=div(l."unitPriceMinor"::numeric*c.discount_value::numeric,10000)::bigint;
  total:=total+take::numeric*unit_discount;
  IF take>0 OR q>0 THEN
   allocations:=allocations||jsonb_build_array(jsonb_build_object('itemId',l."itemId",'quantity',l.quantity,
    'unitPriceMinor',l."unitPriceMinor",'identityVersion',l."identityVersion",'qualifyingQuantity',q,
    'rewardQuantity',take,'unitDiscountMinor',unit_discount,'discountMinor',take*unit_discount));
  END IF;
 END LOOP;
 IF needed<>0 OR total>9007199254740991 THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('discountMinor',total::bigint,'allocations',allocations,'groups',groups);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.quantity_discount(c promotions.coupons,lines jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.quantity_coupon_json(target_coupon bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('buyQuantity',t.buy_quantity,'rewardQuantity',t.reward_quantity,
  'qualifyingItemIds',coalesce(jsonb_agg(i.item_id ORDER BY i.item_id) FILTER(WHERE i.qualifies),'[]'),
  'rewardItemIds',coalesce(jsonb_agg(i.item_id ORDER BY i.item_id) FILTER(WHERE i.rewards),'[]'))
 FROM promotions.quantity_coupon_terms t JOIN promotions.quantity_coupon_items i USING(coupon_id)
 WHERE t.coupon_id=target_coupon GROUP BY t.buy_quantity,t.reward_quantity;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.quantity_coupon_json(target_coupon bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.coupon_json(c promotions.coupons) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'storeId',c.store_id,'code',c.code,'title',c.title,
  'discountType',c.discount_type,'discountValue',c.discount_value,'currency',c.currency,
  'minSubtotalMinor',c.min_subtotal_minor,'maxRedemptions',c.max_redemptions,'redeemedCount',c.redeemed_count,
  'fundingSource',c.funding_source,'active',c.active,'startsAt',c.starts_at,'expiresAt',c.expires_at,
  'revision',c.revision,'createdAt',c.created_at,'updatedAt',c.updated_at,'firstOrderOnly',c.first_order_only,
  'customerBound',c.bound_person_id IS NOT NULL)
  || CASE WHEN c.discount_type='buy_x_get_y' THEN jsonb_build_object('quantityOffer',promotions.quantity_coupon_json(c.id))
     ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.coupon_json(c promotions.coupons) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.create_quantity_store_coupon(subject uuid,target_store bigint,coupon_code text,coupon_title text, reward_bps bigint,min_sub bigint,max_red integer,is_active boolean,s_at timestamptz,e_at timestamptz,first_order boolean, buy_qty integer,reward_qty integer,qualifying bigint[],rewards bigint[],request_key uuid,code_digest bytea) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb; target bigint; existing jsonb; qids bigint[]; rids bigint[]; c promotions.coupons;
BEGIN
 IF NOT promotions.owns_store(subject,target_store) THEN RETURN NULL; END IF;
 IF buy_qty IS NULL OR buy_qty NOT BETWEEN 1 AND 100 OR reward_qty IS NULL OR reward_qty NOT BETWEEN 1 AND 100
  OR reward_bps IS NULL OR reward_bps NOT BETWEEN 1 AND 10000
  OR coalesce(cardinality(qualifying),0) NOT BETWEEN 1 AND 50 OR coalesce(cardinality(rewards),0) NOT BETWEEN 1 AND 50
  OR array_ndims(qualifying)<>1 OR array_ndims(rewards)<>1
  OR (request_key IS NULL)<>(code_digest IS NULL) THEN RETURN '400'::jsonb; END IF;
 SELECT array_agg(DISTINCT id ORDER BY id) INTO qids FROM unnest(qualifying) id WHERE id>0;
 SELECT array_agg(DISTINCT id ORDER BY id) INTO rids FROM unnest(rewards) id WHERE id>0;
 IF cardinality(qids) IS DISTINCT FROM cardinality(qualifying) OR cardinality(rids) IS DISTINCT FROM cardinality(rewards)
  OR EXISTS(SELECT FROM unnest(qids||rids) id WHERE NOT EXISTS(
   SELECT FROM catalog.store_items i WHERE i.id=id AND i.store_id=target_store
    AND NOT EXISTS(SELECT FROM inventory.variable_sale_units v WHERE v.stock_id=i.stock_id))) THEN RETURN '400'::jsonb; END IF;
 IF request_key IS NOT NULL THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('promotions:bound-coupon:'||target_store::text||':'||request_key::text,0));
  SELECT * INTO c FROM promotions.coupons WHERE store_id=target_store AND creation_request_id=request_key;
  IF FOUND AND c.discount_type<>'buy_x_get_y' THEN RETURN '409'::jsonb; END IF;
 END IF;
 IF request_key IS NULL THEN
  result:=promotions.create_store_coupon_with_eligibility(subject,target_store,coupon_code,coupon_title,'percent_bps',
   reward_bps,NULL,min_sub,max_red,is_active,s_at,e_at,first_order);
 ELSE
  result:=promotions.create_bound_store_coupon(subject,target_store,coupon_code,coupon_title,'percent_bps',
   reward_bps,NULL,min_sub,max_red,is_active,s_at,e_at,first_order,request_key,code_digest);
 END IF;
 IF result IS NULL OR jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 target:=(result->>'id')::bigint;
 SELECT * INTO c FROM promotions.coupons WHERE id=target FOR UPDATE;
 existing:=promotions.quantity_coupon_json(target);
 IF existing IS NOT NULL THEN
  IF existing IS DISTINCT FROM jsonb_build_object('buyQuantity',buy_qty,'rewardQuantity',reward_qty,
    'qualifyingItemIds',to_jsonb(qids),'rewardItemIds',to_jsonb(rids)) THEN RETURN '409'::jsonb; END IF;
  RETURN promotions.coupon_json(c);
 END IF;
 UPDATE promotions.coupons SET discount_type='buy_x_get_y' WHERE id=target RETURNING * INTO c;
 INSERT INTO promotions.quantity_coupon_terms VALUES(target,buy_qty,reward_qty);
 INSERT INTO promotions.quantity_coupon_items(coupon_id,item_id,qualifies,rewards)
 SELECT target,id,id=ANY(qids),id=ANY(rids) FROM (SELECT DISTINCT unnest(qids||rids) id) x;
 RETURN promotions.coupon_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.create_quantity_store_coupon(subject uuid,target_store bigint,coupon_code text,coupon_title text, reward_bps bigint,min_sub bigint,max_red integer,is_active boolean,s_at timestamptz,e_at timestamptz,first_order boolean, buy_qty integer,reward_qty integer,qualifying bigint[],rewards bigint[],request_key uuid,code_digest bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.create_quantity_store_coupon(subject uuid,target_store bigint,coupon_code text,coupon_title text, reward_bps bigint,min_sub bigint,max_red integer,is_active boolean,s_at timestamptz,e_at timestamptz,first_order boolean, buy_qty integer,reward_qty integer,qualifying bigint[],rewards bigint[],request_key uuid,code_digest bytea) TO scope_runtime;
