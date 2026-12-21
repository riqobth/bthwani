-- +goose Up
CREATE TABLE inventory.branch_counts (
 request_id uuid PRIMARY KEY,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 store_id bigint NOT NULL,
 offer_id bigint NOT NULL REFERENCES catalog.store_items(id),
 stock_id uuid NOT NULL REFERENCES inventory.stock(id),
 branch_id uuid NOT NULL,
 expected_movement bigint NOT NULL REFERENCES inventory.movements(id),
 physical_qty integer NOT NULL CHECK(physical_qty>=0),
 receipt jsonb NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(store_id,branch_id) REFERENCES merchants.store_branches(store_id,id)
);
REVOKE ALL ON inventory.branch_counts FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.count_branch_stock(subject uuid,target_store bigint,target_offer bigint,
 request_key uuid,target_stock uuid,branch uuid,expected_movement bigint,physical integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; parent uuid; s inventory.stock%ROWTYPE; prior inventory.branch_counts%ROWTYPE;
 latest bigint; held numeric; remaining numeric; receipt jsonb;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  target_stock IS NULL OR branch IS NULL OR expected_movement IS NULL OR expected_movement<1 OR physical IS NULL OR physical<0
 THEN RETURN '400'::jsonb; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.branch-count:'||request_key::text,0));
 -- Transfer locks the parent before the branch stock. Use the same order.
 SELECT stock.id INTO parent FROM inventory.stock stock JOIN catalog.store_items i ON i.stock_id=stock.id
 WHERE i.store_id=target_store AND i.id=target_offer AND stock.branch_id IS NULL FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO s FROM inventory.stock WHERE id=target_stock AND parent_stock_id=parent
  AND branch_store_id=target_store AND branch_id=branch FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.branch_counts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.branch_id,prior.expected_movement,prior.physical_qty)
    =(actor,target_store,target_offer,target_stock,branch,expected_movement,physical)
  THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 SELECT max(id) INTO latest FROM inventory.movements WHERE stock_id=s.id;
 IF latest IS DISTINCT FROM expected_movement THEN RETURN '409'::jsonb; END IF;
 SELECT coalesce(sum(quantity::numeric),0) INTO held FROM inventory.reservations WHERE stock_id=s.id AND state='held';
 remaining:=physical-held;
 IF remaining NOT BETWEEN 0 AND 2147483647 OR EXISTS(
  SELECT FROM catalog.store_items WHERE stock_id=parent AND revision=9223372036854775807)
 THEN RETURN '409'::jsonb; END IF;
 PERFORM inventory.recount_available(s.id,s.unit,remaining::integer);
 IF remaining<>s.available_qty THEN PERFORM catalog.bump_stock_offer_revisions(parent); END IF;
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,
  'stockId',s.id,'branchId',branch,'expectedMovement',expected_movement::text,'unit',s.unit,'physicalQty',physical,
  'heldQty',held::integer,'availableBefore',s.available_qty,'availableAfter',remaining::integer);
 INSERT INTO inventory.branch_counts(request_id,actor_id,store_id,offer_id,stock_id,branch_id,expected_movement,physical_qty,receipt)
 VALUES(request_key,actor,target_store,target_offer,s.id,branch,expected_movement,physical,receipt);
 RETURN receipt;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.count_branch_stock(uuid,bigint,bigint,uuid,uuid,uuid,bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.count_branch_stock(uuid,bigint,bigint,uuid,uuid,uuid,bigint,integer) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.owner_stock_locations(subject uuid,target_store bigint,target_offer bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'stockId',s.id,'unit',s.unit,
      'availableQty',s.available_qty,'revision',o.revision::text,
      'branches',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'enabled',b.enabled,
            'availableQty',coalesce(bs.available_qty,0),
            'heldQty',(SELECT coalesce(sum(r.quantity::numeric),0)::text FROM inventory.reservations r
                       WHERE r.stock_id=bs.id AND r.state='held'),
            'countBasis',CASE WHEN bs.id IS NULL THEN NULL ELSE jsonb_build_object('stockId',bs.id,
              'expectedMovement',(SELECT max(m.id)::text FROM inventory.movements m WHERE m.stock_id=bs.id)) END)
          ORDER BY b.name,b.id),'[]'::jsonb)
          FROM merchants.store_branches b
          LEFT JOIN inventory.stock bs ON bs.parent_stock_id=s.id AND bs.branch_id=b.id
          WHERE b.store_id=o.store_id),
      'lastTransfer',(SELECT t.receipt FROM inventory.branch_transfers t WHERE t.stock_id=s.id
               ORDER BY t.sequence_id DESC LIMIT 1))
    FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_offer;
$$;
-- +goose StatementEnd

-- +goose Down
-- Preserve count receipts and movements through forward recovery.
