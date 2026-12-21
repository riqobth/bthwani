-- +goose Up
-- Counts cover unlocated stock, including its held reservations. Branch counts
-- require their own location-specific workflow.
CREATE TABLE inventory.central_counts (
 request_id uuid PRIMARY KEY,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 store_id bigint NOT NULL,
 offer_id bigint NOT NULL REFERENCES catalog.store_items(id),
 stock_id uuid NOT NULL REFERENCES inventory.stock(id),
 expected_movement bigint NOT NULL REFERENCES inventory.movements(id),
 physical_qty integer NOT NULL CHECK(physical_qty>=0),
 receipt jsonb NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON inventory.central_counts FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.count_central_stock(subject uuid,target_store bigint,target_offer bigint,
 request_key uuid,target_stock uuid,expected_movement bigint,physical integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; s inventory.stock%ROWTYPE; prior inventory.central_counts%ROWTYPE;
 latest bigint; held numeric; remaining numeric; receipt jsonb;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  target_stock IS NULL OR expected_movement IS NULL OR expected_movement<1 OR physical IS NULL OR physical<0
 THEN RETURN '400'::jsonb; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.central-count:'||request_key::text,0));
 SELECT stock.* INTO s FROM inventory.stock stock JOIN catalog.store_items i ON i.stock_id=stock.id
 WHERE i.store_id=target_store AND i.id=target_offer AND stock.id=target_stock AND stock.branch_id IS NULL
 FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.central_counts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.expected_movement,prior.physical_qty)
    =(actor,target_store,target_offer,target_stock,expected_movement,physical)
  THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 SELECT max(id) INTO latest FROM inventory.movements WHERE stock_id=s.id;
 IF latest IS DISTINCT FROM expected_movement THEN RETURN '409'::jsonb; END IF;
 SELECT coalesce(sum(quantity::numeric),0) INTO held FROM inventory.reservations WHERE stock_id=s.id AND state='held';
 remaining:=physical-held;
 IF remaining NOT BETWEEN 0 AND 2147483647 OR EXISTS(
  SELECT FROM catalog.store_items WHERE stock_id=s.id AND revision=9223372036854775807)
 THEN RETURN '409'::jsonb; END IF;
 PERFORM inventory.recount_available(s.id,s.unit,remaining::integer);
 IF remaining<>s.available_qty THEN PERFORM catalog.bump_stock_offer_revisions(s.id); END IF;
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,
  'stockId',s.id,'expectedMovement',expected_movement::text,'unit',s.unit,'physicalQty',physical,
  'heldQty',held::integer,'availableBefore',s.available_qty,'availableAfter',remaining::integer);
 INSERT INTO inventory.central_counts(request_id,actor_id,store_id,offer_id,stock_id,expected_movement,physical_qty,receipt)
 VALUES(request_key,actor,target_store,target_offer,s.id,expected_movement,physical,receipt);
 RETURN receipt;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.count_central_stock(uuid,bigint,bigint,uuid,uuid,bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.count_central_stock(uuid,bigint,bigint,uuid,uuid,bigint,integer) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves count evidence and stock movements.
