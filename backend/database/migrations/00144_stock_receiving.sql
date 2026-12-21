-- +goose Up
CREATE TABLE inventory.stock_receipts (
 request_id uuid PRIMARY KEY,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 store_id bigint NOT NULL,
 offer_id bigint NOT NULL REFERENCES catalog.store_items(id),
 stock_id uuid NOT NULL REFERENCES inventory.stock(id),
 reference text NOT NULL CHECK(char_length(reference) BETWEEN 1 AND 120 AND reference=btrim(reference) AND reference !~ '[[:cntrl:]]'),
 quantity integer NOT NULL CHECK(quantity>0),
 receipt jsonb NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(stock_id,reference)
);
REVOKE ALL ON inventory.stock_receipts FROM PUBLIC,scope_runtime;
ALTER TABLE inventory.movements
 ADD COLUMN receipt_id uuid REFERENCES inventory.stock_receipts(request_id),
 DROP CONSTRAINT movements_kind_check,
 DROP CONSTRAINT movement_quantity_basis,
 ADD CONSTRAINT movements_kind_check CHECK(kind IN ('opening','recount','unit_recount','reserve','release','consume','transfer_in','transfer_out','receive')),
 ADD CONSTRAINT movement_receipt_identity CHECK((kind='receive')=(receipt_id IS NOT NULL)),
 ADD CONSTRAINT movement_quantity_basis CHECK((order_id IS NOT NULL OR transfer_id IS NOT NULL OR receipt_id IS NOT NULL)=(quantity IS NOT NULL)),
 ADD CONSTRAINT movement_receipt_balance CHECK(kind<>'receive' OR available_after::bigint-available_before=quantity);
CREATE UNIQUE INDEX stock_receipt_one_movement ON inventory.movements(receipt_id) WHERE receipt_id IS NOT NULL;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_stock(subject uuid,target_store bigint,target_offer bigint,request_key uuid,
 target_stock uuid,units integer,delivery_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; s inventory.stock%ROWTYPE; prior inventory.stock_receipts%ROWTYPE;
 resulting bigint; receipt jsonb;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR target_stock IS NULL OR
  units IS NULL OR units<1 OR delivery_reference IS NULL OR char_length(delivery_reference) NOT BETWEEN 1 AND 120 OR
  delivery_reference<>btrim(delivery_reference) OR delivery_reference ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 SELECT stock.* INTO s FROM inventory.stock stock JOIN catalog.store_items i ON i.stock_id=stock.id
 WHERE i.store_id=target_store AND i.id=target_offer AND stock.id=target_stock AND stock.branch_id IS NULL
 FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.stock_receipts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.quantity,prior.reference)
    =(actor,target_store,target_offer,target_stock,units,delivery_reference) THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 resulting:=s.available_qty::bigint+units;
 IF resulting>2147483647 OR EXISTS(SELECT FROM catalog.store_items WHERE stock_id=s.id AND revision=9223372036854775807)
  OR EXISTS(SELECT FROM inventory.stock_receipts WHERE stock_id=s.id AND reference=delivery_reference)
 THEN RETURN '409'::jsonb; END IF;
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,'stockId',s.id,
  'reference',delivery_reference,'quantity',units,'unit',s.unit,'availableBefore',s.available_qty,'availableAfter',resulting);
 INSERT INTO inventory.stock_receipts(request_id,actor_id,store_id,offer_id,stock_id,reference,quantity,receipt)
 VALUES(request_key,actor,target_store,target_offer,s.id,delivery_reference,units,receipt);
 UPDATE inventory.stock SET available_qty=resulting WHERE id=s.id;
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,receipt_id)
 VALUES(s.id,'receive','native',s.unit,s.unit,s.available_qty,resulting,units,request_key);
 PERFORM catalog.bump_stock_offer_revisions(s.id);
 RETURN receipt;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_stock(uuid,bigint,bigint,uuid,uuid,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_stock(uuid,bigint,bigint,uuid,uuid,integer,text) TO scope_runtime;

-- +goose Down
-- Preserve receiving evidence and stock movements through forward recovery.
