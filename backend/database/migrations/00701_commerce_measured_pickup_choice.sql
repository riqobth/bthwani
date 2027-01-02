-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_measured_pickup_order(subject uuid, target_store bigint, request_key uuid, item bigint, kind text, requested_base integer, expected_revision bigint, expected_rate bigint, expected_currency text, pickup_branch uuid, pickup_revision bigint, central_pickup jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE existing bigint; result bigint; pickup jsonb; person bigint; mode text; automatic_code text; tender text; wallet_share bigint; ord commerce.orders%ROWTYPE; split finance.order_tender_splits%ROWTYPE; confirmed boolean; qualification jsonb; required boolean;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR item IS NULL OR item NOT BETWEEN 1 AND 9007199254740991
  OR target_store IS NULL OR target_store NOT BETWEEN 1 AND 9007199254740991
  OR kind IS NULL OR kind NOT IN ('mass','volume','length')
  OR requested_base IS NULL OR requested_base<1 OR expected_revision IS NULL OR expected_revision<1
  OR expected_rate IS NULL OR expected_rate NOT BETWEEN 0 AND 9007199254740991
  OR expected_currency IS NULL OR expected_currency !~ '^[A-Z]{3}$'
  OR catalog.measured_price_minor(expected_rate,requested_base) IS NULL
  OR (pickup_branch IS NULL)<>(pickup_revision IS NULL)
  OR (pickup_branch IS NOT NULL AND pickup_revision<1)
  OR (pickup_branch IS NULL)=(central_pickup IS NULL)
  OR (central_pickup IS NOT NULL AND (
    jsonb_typeof(central_pickup) IS DISTINCT FROM 'object'
    OR jsonb_typeof(central_pickup->'name') IS DISTINCT FROM 'string'
    OR jsonb_typeof(central_pickup->'city') IS DISTINCT FROM 'string'
    OR jsonb_typeof(central_pickup->'address') IS DISTINCT FROM 'string'
    OR char_length(central_pickup->>'name') NOT BETWEEN 1 AND 100
    OR char_length(central_pickup->>'city') NOT BETWEEN 1 AND 80
    OR char_length(central_pickup->>'address') NOT BETWEEN 1 AND 240
    OR central_pickup IS DISTINCT FROM jsonb_build_object('name',central_pickup->>'name',
       'city',central_pickup->>'city','address',central_pickup->>'address')
  ))
 THEN RETURN -2; END IF;
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
 WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN -4; END IF;
 -- Recheck the canonical durable intent under the same Person lock even for
 -- direct database callers. The generic guard remains the HTTP transaction's
 -- first fence. A saved request cannot be repurposed for a different measure.
 IF EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key AND
   (a.customer_person_id<>person OR a.reviewed_body->>'storeId' IS DISTINCT FROM target_store::text
    OR a.reviewed_body->>'requestId' IS DISTINCT FROM request_key::text
    OR a.reviewed_body->>'handoverMethod' IS DISTINCT FROM 'pickup'
    OR a.reviewed_body ? 'couponCode' OR a.reviewed_body ? 'deliveryDestination'
    OR a.reviewed_body ? 'deliverySource' OR a.reviewed_body ? 'savedAddressId'
    OR jsonb_typeof(a.reviewed_body->'items') IS DISTINCT FROM 'array'
    OR CASE WHEN jsonb_typeof(a.reviewed_body->'items')='array' THEN jsonb_array_length(a.reviewed_body->'items') ELSE -1 END<>1
    OR a.reviewed_body#>>'{items,0,itemId}' IS DISTINCT FROM item::text
    OR a.reviewed_body#>>'{items,0,quantity}' IS DISTINCT FROM '1'
    OR a.reviewed_body#>>'{items,0,expected,unit}' IS DISTINCT FROM
       (requested_base::text||' '||inventory.measured_base_unit(kind))
    OR a.reviewed_body#>>'{items,0,expected,priceMinor}' IS DISTINCT FROM
       catalog.measured_price_minor(expected_rate,requested_base)::text
    OR a.reviewed_body#>>'{items,0,expected,currency}' IS DISTINCT FROM expected_currency
    OR a.reviewed_body#>'{items,0,measuredQuantity}' IS DISTINCT FROM
       jsonb_build_object('kind',kind,'baseUnit',inventory.measured_base_unit(kind),
         'requestedBase',requested_base,'basisBase',1000,'rateMinor',expected_rate,
         'currency',expected_currency,'offerRevision',expected_revision::text,
         'amountMinor',catalog.measured_price_minor(expected_rate,requested_base))
    OR a.reviewed_body#>>'{pickupSelection,branchId}' IS DISTINCT FROM pickup_branch::text
    OR a.reviewed_body#>>'{pickupSelection,revision}' IS DISTINCT FROM pickup_revision::text
    OR a.reviewed_body->'centralPickup' IS DISTINCT FROM central_pickup))
 THEN RETURN -1; END IF;
 IF NOT EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key)
  AND EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.customer_person_id=person AND NOT a.closed
    AND (a.reviewed_body->>'storeId'=target_store::text OR a.reviewed_body->>'storeId' IS NULL))
 THEN RETURN -1; END IF;
 existing:=commerce.customer_order_request(subject,request_key);
 -- Go uses guard_checkout_attempt in the same transaction. A closed attempt
 -- must also remain fenced at this owner if a delayed command arrives.
 IF existing=0 AND EXISTS(SELECT FROM commerce.checkout_attempts
   WHERE request_id=request_key AND closed) THEN RETURN -1; END IF;
 IF existing>0 THEN
  SELECT location INTO pickup FROM commerce.order_pickup_locations WHERE order_id=existing;
  IF (pickup->>'branchId') IS DISTINCT FROM pickup_branch::text
   OR (pickup->>'revision') IS DISTINCT FROM pickup_revision::text
   OR (central_pickup IS NOT NULL AND pickup IS DISTINCT FROM central_pickup)
  THEN RETURN -1; END IF;
 ELSIF pickup_branch IS NOT NULL THEN
  PERFORM 1 FROM merchants.store_branches b
  JOIN geography.service_areas sa ON sa.id=b.service_area_id AND sa.active
  JOIN geography.cities c ON c.id=sa.city_id AND c.active
  WHERE b.store_id=target_store AND b.id=pickup_branch AND b.enabled AND b.pickup_public
    AND b.revision=pickup_revision FOR SHARE OF b,sa,c;
  IF NOT FOUND THEN RETURN -1; END IF;
  SELECT location INTO pickup FROM merchants.available_pickup_branches
   WHERE store_id=target_store AND id=pickup_branch;
  IF NOT FOUND THEN RETURN -1; END IF;
 ELSE
  -- Pin the published central destination while the shared order owner
  -- validates availability and reserves stock. Replays use the stored snapshot.
  SELECT jsonb_build_object('name',s.name,'city',d.city,'address',d.address)
   INTO pickup FROM merchants.stores s
   JOIN merchants.store_drafts d ON d.store_id=s.id AND d.stage='published'
   WHERE s.id=target_store FOR SHARE OF s,d;
  IF NOT FOUND OR pickup IS DISTINCT FROM central_pickup THEN RETURN -1; END IF;
 END IF;
 result:=commerce.create_order_on_stock_typed(subject,target_store,request_key,ARRAY[item],
  ARRAY[requested_base],'pickup',NULL,NULL,NULL,pickup_branch,kind,expected_revision,expected_rate,expected_currency);
 IF result<=0 THEN RETURN result; END IF;
 -- Compare the reviewed title with the immutable line, including replay.
 -- Raising here rolls back any newly created order and inventory effects.
 IF EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key AND
   a.reviewed_body#>>'{items,0,expected,title}' IS DISTINCT FROM
   (SELECT oi.title FROM commerce.order_items oi WHERE oi.order_id=result AND oi.item_id=item))
 THEN RAISE EXCEPTION 'Measured review title changed' USING ERRCODE='BM002'; END IF;
 SELECT coalesce(v.payment_mode,'wallet') INTO mode FROM finance.order_commission_terms t
 LEFT JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id WHERE t.order_id=result;
 -- The reviewed intent is the source of the tender, including on replay.
 SELECT coalesce(a.reviewed_body->>'paymentMode','wallet'),
        (a.reviewed_body->>'walletMinor')::bigint,
        coalesce((a.reviewed_body->>'riskConfirmed')::boolean,false)
 INTO tender,wallet_share,confirmed FROM commerce.checkout_attempts a
 WHERE a.request_id=request_key AND a.customer_person_id=person;
 IF NOT FOUND THEN tender:='wallet'; confirmed:=false; END IF;
 SELECT * INTO STRICT ord FROM commerce.orders WHERE id=result;
 IF mode='choice' AND ord.total_minor>0 AND NOT EXISTS (
   SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key
    AND a.customer_person_id=person AND a.reviewed_body->>'paymentMode' IN ('wallet','cash','mixed'))
 THEN RAISE EXCEPTION 'Measured payment choice required' USING ERRCODE='BM001'; END IF;
 IF tender NOT IN ('wallet','cash','mixed') OR mode IS NULL
   OR (NOT finance.agreement_allows_tender(mode,tender) AND NOT (tender='wallet' AND ord.total_minor=0))
   OR (tender IN ('cash','mixed') AND NOT EXISTS (
      SELECT FROM finance.order_commission_terms t JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
      WHERE t.order_id=result AND v.collector='store' AND v.scope='synthetic_preview' AND v.currency=ord.currency))
   OR (tender IN ('cash','mixed') AND EXISTS(SELECT FROM finance.platform_offer_allocations WHERE order_id=result))
   OR (tender='mixed' AND (wallet_share IS NULL OR wallet_share<1 OR wallet_share>=ord.total_minor))
   OR (tender<>'mixed' AND wallet_share IS NOT NULL)
   OR (tender='cash' AND ord.total_minor<=0)
 THEN RAISE EXCEPTION 'Unsupported measured payment terms' USING ERRCODE='BM001'; END IF;
 IF existing>0 THEN
  IF tender='wallet' AND EXISTS(SELECT FROM finance.order_tenders WHERE order_id=result)
   OR tender<>'wallet' AND NOT EXISTS(SELECT FROM finance.order_tenders ot WHERE ot.order_id=result AND ot.mode=tender)
   OR tender='mixed' AND NOT EXISTS(SELECT FROM finance.order_tender_splits WHERE order_id=result
      AND wallet_minor=wallet_share AND cash_minor=ord.total_minor-wallet_share AND currency=ord.currency)
   OR tender IN ('cash','mixed') AND confirmed IS DISTINCT FROM
      EXISTS(SELECT FROM commerce.cash_order_confirmations WHERE order_id=result)
  THEN RAISE EXCEPTION 'Conflicting measured payment' USING ERRCODE='BM001'; END IF;
 ELSE
  IF EXISTS(SELECT FROM finance.order_tenders WHERE order_id=result)
    OR EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=result)
  THEN RAISE EXCEPTION 'Conflicting measured order' USING ERRCODE='BM001'; END IF;
  SELECT a.reviewed_body#>>'{automaticDiscountReview,code}' INTO automatic_code
   FROM commerce.checkout_attempts a WHERE a.request_id=request_key AND a.customer_person_id=person;
  PERFORM commerce.validate_public_discount(request_key,result,automatic_code);
  IF automatic_code IS NOT NULL THEN PERFORM commerce.apply_order_coupon(target_store,automatic_code,result); END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=result;
  IF tender IN ('cash','mixed') THEN
   qualification:=commerce.customer_order_qualification(subject);
   IF qualification IS NULL THEN RAISE EXCEPTION 'Missing qualification' USING ERRCODE='BM001'; END IF;
   required:=(qualification->>'verifiedSuccessfulOrderCount')::integer<3;
   IF required AND NOT confirmed THEN RAISE EXCEPTION 'Cash confirmation required' USING ERRCODE='BM001'; END IF;
   IF tender='mixed' AND wallet_share>=ord.total_minor OR ord.total_minor<=0
   THEN RAISE EXCEPTION 'Invalid measured split' USING ERRCODE='BM001'; END IF;
   IF tender='mixed' THEN
    PERFORM finance.record_order_tender(result,'mixed',wallet_share,ord.total_minor-wallet_share,ord.currency);
   ELSE
    PERFORM finance.record_order_tender(result,'cash',NULL,NULL,NULL);
   END IF;
   IF confirmed THEN INSERT INTO commerce.cash_order_confirmations(order_id,required_at_creation) VALUES(result,required); END IF;
  END IF;
 END IF;
 IF existing=0 AND pickup IS NOT NULL THEN
  INSERT INTO commerce.order_pickup_locations(order_id,location) VALUES(result,pickup);
 END IF;
 RETURN result;
EXCEPTION WHEN SQLSTATE 'BT006' THEN RETURN -6;
 WHEN SQLSTATE 'BM001' THEN RETURN -3;
 WHEN SQLSTATE 'BM002' THEN RETURN -1;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_measured_pickup_order(subject uuid, target_store bigint, request_key uuid, item bigint, kind text, requested_base integer, expected_revision bigint, expected_rate bigint, expected_currency text, pickup_branch uuid, pickup_revision bigint, central_pickup jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_measured_pickup_order(subject uuid, target_store bigint, request_key uuid, item bigint, kind text, requested_base integer, expected_revision bigint, expected_rate bigint, expected_currency text, pickup_branch uuid, pickup_revision bigint, central_pickup jsonb) TO scope_runtime;
