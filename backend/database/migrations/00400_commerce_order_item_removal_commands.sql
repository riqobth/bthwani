-- +goose Up
-- A Merchant proposes a change. Only the current payer can decide it.
-- Owner effects are committed with the decision in one order-locked transaction.
-- +goose StatementBegin
CREATE FUNCTION commerce.order_item_removal_actor(subject uuid,target bigint,target_store bigint) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; actor bigint;
BEGIN
 SELECT p.id INTO person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
  WHERE l.provider_subject=subject FOR KEY SHARE OF p;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF target_store IS NULL THEN
  SELECT l.person_id INTO actor FROM commerce.orders o JOIN identity.identity_links l
   ON l.person_id=o.customer_person_id AND l.provider_subject=subject
   WHERE o.id=target AND l.person_id=person FOR SHARE OF l;
 ELSE
  SELECT m.person_id INTO actor FROM commerce.orders o
   JOIN merchants.store_owners so ON so.store_id=o.store_id
   JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
   JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
   WHERE o.id=target AND o.store_id=target_store AND m.person_id=person FOR SHARE OF so,m,l,g;
 END IF;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_item_removal_actor(subject uuid,target bigint,target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_item_removal_json(p commerce.order_item_removal_proposals) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object(
  'proposalId',p.id,'orderId',p.order_id,'expectedRevision',p.expected_revision::text,
  'itemIds',to_jsonb(p.item_ids),'reason',p.reason,
  'state',CASE WHEN d.proposal_id IS NOT NULL THEN CASE WHEN d.accepted THEN 'accepted' ELSE 'rejected' END
    WHEN o.revision<>p.expected_revision THEN 'stale' ELSE 'pending' END,
  'resultRevision',d.result_revision::text,
  'quote',jsonb_build_object('currentTotalMinor',p.quote->'currentTotalMinor',
    'newTotalMinor',p.quote->'newTotalMinor','subtotalMinor',p.quote->'subtotalMinor',
    'discountMinor',p.quote->'discountMinor','currency',p.quote->'currency',
    'currentWalletMinor',p.quote->'currentWalletMinor','newWalletMinor',p.quote->'newWalletMinor',
    'currentCashMinor',p.quote->'currentCashMinor','newCashMinor',p.quote->'newCashMinor',
    'walletReleaseMinor',p.quote->'walletReleaseMinor'))
 FROM commerce.orders o LEFT JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id
 WHERE o.id=p.order_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_item_removal_json(p commerce.order_item_removal_proposals) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.read_order_item_removal(subject uuid,target bigint,target_store bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE p commerce.order_item_removal_proposals%ROWTYPE;
BEGIN
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 IF commerce.order_item_removal_actor(subject,target,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM commerce.orders WHERE id=target FOR SHARE;
 IF commerce.order_item_removal_actor(subject,target,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO p FROM commerce.order_item_removal_proposals WHERE order_id=target
  ORDER BY expected_revision DESC,created_at DESC,id DESC LIMIT 1;
 IF NOT FOUND THEN RETURN 'null'::jsonb; END IF;
 RETURN commerce.order_item_removal_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.read_order_item_removal(subject uuid,target bigint,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_order_item_removal(subject uuid,target bigint,target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.propose_order_item_removal(subject uuid,target_store bigint,target bigint,expected bigint,request_key uuid,items bigint[],reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; p commerce.order_item_removal_proposals%ROWTYPE; actor bigint; q jsonb;
BEGIN
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 OR target_store IS NULL
  OR target_store NOT BETWEEN 1 AND 9007199254740991 OR expected IS NULL OR expected<1
  OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR items IS NULL OR cardinality(items) NOT BETWEEN 1 AND 100 OR array_position(items,NULL) IS NOT NULL
  OR items IS DISTINCT FROM ARRAY(SELECT DISTINCT x FROM unnest(items) x ORDER BY x)
  OR EXISTS(SELECT FROM unnest(items) x WHERE x NOT BETWEEN 1 AND 9007199254740991)
  OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 240 OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('commerce:item-removal-proposal:'||request_key::text,0));
 actor:=commerce.order_item_removal_actor(subject,target,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target FOR UPDATE;
 IF NOT FOUND OR commerce.order_item_removal_actor(subject,target,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO p FROM commerce.order_item_removal_proposals WHERE id=request_key;
 IF FOUND THEN
  IF (p.order_id,p.expected_revision,p.merchant_person_id,p.item_ids,p.reason)
    IS DISTINCT FROM (target,expected,actor,items,reason) THEN RETURN '409'::jsonb; END IF;
  RETURN commerce.order_item_removal_json(p);
 END IF;
 IF o.revision<>expected OR o.status NOT IN ('accepted','ready') OR o.revision=9223372036854775807
  OR NOT fulfillment.prepare_order_item_change(target,clock_timestamp(),false)
  OR EXISTS(SELECT FROM commerce.order_item_removal_proposals v
     LEFT JOIN commerce.order_item_removal_decisions d ON d.proposal_id=v.id
     WHERE v.order_id=target AND v.expected_revision=expected AND d.proposal_id IS NULL)
 THEN RETURN '409'::jsonb; END IF;
 IF (SELECT count(*) FROM commerce.effective_order_items WHERE order_id=target AND item_id=ANY(items))<>cardinality(items)
  OR (SELECT count(*) FROM commerce.effective_order_items WHERE order_id=target)<=cardinality(items)
 THEN RETURN '409'::jsonb; END IF;
 IF inventory.order_item_removal_plan(target,items) IS NULL THEN RETURN '409'::jsonb; END IF;
 q:=finance.quote_order_item_removal(target,items);
 IF q IS NULL OR jsonb_typeof(q)<>'object' THEN RETURN '409'::jsonb; END IF;
 INSERT INTO commerce.order_item_removal_proposals(id,order_id,expected_revision,merchant_person_id,item_ids,reason,quote)
 VALUES(request_key,target,expected,actor,items,reason,q) RETURNING * INTO p;
 RETURN commerce.order_item_removal_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.propose_order_item_removal(subject uuid,target_store bigint,target bigint,expected bigint,request_key uuid,items bigint[],reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.propose_order_item_removal(subject uuid,target_store bigint,target bigint,expected bigint,request_key uuid,items bigint[],reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.decide_order_item_removal(subject uuid,target bigint,proposal uuid,expected bigint,request_key uuid,accept boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; p commerce.order_item_removal_proposals%ROWTYPE;
 d commerce.order_item_removal_decisions%ROWTYPE; actor bigint; q jsonb; result bigint;
BEGIN
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 OR proposal IS NULL OR expected IS NULL OR expected<1
  OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR accept IS NULL
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('commerce:item-removal-decision:'||request_key::text,0));
 actor:=commerce.order_item_removal_actor(subject,target,NULL);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target FOR UPDATE;
 IF NOT FOUND OR commerce.order_item_removal_actor(subject,target,NULL) IS DISTINCT FROM actor THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO p FROM commerce.order_item_removal_proposals WHERE id=proposal AND order_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO d FROM commerce.order_item_removal_decisions WHERE request_id=request_key;
 IF FOUND THEN
  IF (d.proposal_id,d.payer_person_id,d.accepted,p.expected_revision)
   IS DISTINCT FROM (proposal,actor,accept,expected) THEN RETURN '409'::jsonb; END IF;
  RETURN commerce.order_item_removal_json(p);
 END IF;
 IF EXISTS(SELECT FROM commerce.order_item_removal_decisions WHERE proposal_id=proposal)
  OR p.expected_revision<>expected OR o.revision<>expected OR o.revision=9223372036854775807
  OR o.status NOT IN ('accepted','ready') THEN RETURN '409'::jsonb; END IF;
 result:=expected;
 IF accept THEN
  IF commerce.order_item_removal_actor(
    (SELECT l.provider_subject FROM identity.identity_links l WHERE l.person_id=p.merchant_person_id),
    target,o.store_id) IS DISTINCT FROM p.merchant_person_id THEN RETURN '409'::jsonb; END IF;
  q:=finance.quote_order_item_removal(target,p.item_ids);
  IF q IS DISTINCT FROM p.quote OR inventory.order_item_removal_plan(target,p.item_ids) IS NULL THEN RETURN '409'::jsonb; END IF;
  IF NOT fulfillment.prepare_order_item_change(target,clock_timestamp(),true) THEN RETURN '409'::jsonb; END IF;
  -- Owner failures raise to roll back all earlier effects.
  IF NOT inventory.apply_order_item_removal(target,proposal,p.item_ids) THEN
   RAISE EXCEPTION 'Item removal stock evidence requires review' USING ERRCODE='23514'; END IF;
  PERFORM promotions.apply_order_item_adjustment(target,proposal,q);
  PERFORM finance.apply_order_item_adjustment(target,proposal,q);
  result:=expected+1;
 END IF;
 INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
 VALUES(proposal,request_key,actor,accept,result);
 IF accept THEN UPDATE commerce.orders SET revision=result WHERE id=target; END IF;
 RETURN commerce.order_item_removal_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.decide_order_item_removal(subject uuid,target bigint,proposal uuid,expected bigint,request_key uuid,accept boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.decide_order_item_removal(subject uuid,target bigint,proposal uuid,expected bigint,request_key uuid,accept boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.finish_order_stock(target_order bigint, disposition text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    -- Parent locks serialize releases with the same transfers and reservations.
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT oi.catalog_stock_id FROM commerce.effective_order_items oi WHERE oi.order_id=target_order)
    ORDER BY s.id FOR UPDATE OF s;
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT oi.stock_id FROM commerce.effective_order_items oi WHERE oi.order_id=target_order)
    ORDER BY s.id FOR UPDATE OF s;
    PERFORM inventory.finish_reservation(target_order,d.stock_id,disposition)
    FROM (SELECT DISTINCT stock_id FROM commerce.effective_order_items WHERE order_id=target_order) d
    ORDER BY d.stock_id;
    IF disposition='released' THEN
        PERFORM catalog.bump_stock_offer_revisions(d.stock_id)
        FROM (SELECT DISTINCT catalog_stock_id AS stock_id FROM commerce.effective_order_items WHERE order_id=target_order) d
        ORDER BY d.stock_id;
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.finish_order_stock(target_order bigint, disposition text) FROM PUBLIC;
