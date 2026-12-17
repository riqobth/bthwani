-- +goose Up
-- Historical stock stays unlocated; offers and earlier order lines keep their IDs.
ALTER TABLE inventory.stock DROP CONSTRAINT stock_one_per_sku;
ALTER TABLE inventory.stock
    ADD COLUMN parent_stock_id uuid,
    ADD COLUMN branch_store_id bigint,
    ADD COLUMN branch_id uuid,
    ADD CONSTRAINT stock_branch_basis CHECK (
      (parent_stock_id IS NULL AND branch_store_id IS NULL AND branch_id IS NULL)
      OR (parent_stock_id IS NOT NULL AND branch_store_id IS NOT NULL AND branch_id IS NOT NULL AND parent_stock_id<>id)),
    ADD FOREIGN KEY (parent_stock_id,sku_id,unit) REFERENCES inventory.stock(id,sku_id,unit),
    ADD FOREIGN KEY (sku_id,branch_store_id) REFERENCES catalog.store_skus(id,store_id),
    ADD FOREIGN KEY (branch_store_id,branch_id) REFERENCES merchants.store_branches(store_id,id),
    ADD UNIQUE (parent_stock_id,branch_id);
CREATE UNIQUE INDEX stock_unlocated_sku ON inventory.stock(sku_id) WHERE branch_id IS NULL;

CREATE TABLE inventory.branch_transfers (
    request_id uuid PRIMARY KEY,
    sequence_id bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
    actor_id bigint NOT NULL REFERENCES identity.people(id),
    store_id bigint NOT NULL REFERENCES merchants.store_owners(store_id),
    offer_id bigint NOT NULL REFERENCES catalog.store_items(id),
    stock_id uuid NOT NULL REFERENCES inventory.stock(id),
    branch_stock_id uuid NOT NULL REFERENCES inventory.stock(id),
    branch_id uuid NOT NULL,
    direction text NOT NULL CHECK (direction IN ('to_branch','from_branch')),
    quantity integer NOT NULL CHECK (quantity > 0),
    expected_revision bigint NOT NULL CHECK (expected_revision > 0),
    receipt jsonb NOT NULL CHECK (jsonb_typeof(receipt)='object'),
    FOREIGN KEY (store_id,branch_id) REFERENCES merchants.store_branches(store_id,id)
);
CREATE INDEX branch_transfer_source_idx ON inventory.branch_transfers(stock_id,sequence_id DESC);
REVOKE ALL ON inventory.branch_transfers FROM PUBLIC, scope_runtime;

ALTER TABLE inventory.movements
    ADD COLUMN transfer_id uuid REFERENCES inventory.branch_transfers(request_id),
    DROP CONSTRAINT movements_kind_check, DROP CONSTRAINT movements_check3,
    ADD CONSTRAINT movements_kind_check CHECK (kind IN ('opening','recount','unit_recount','reserve','release','consume','transfer_in','transfer_out')),
    ADD CONSTRAINT movement_transfer_identity CHECK ((kind IN ('transfer_in','transfer_out'))=(transfer_id IS NOT NULL)),
    ADD CONSTRAINT movement_quantity_basis CHECK ((order_id IS NOT NULL OR transfer_id IS NOT NULL)=(quantity IS NOT NULL)),
    ADD CONSTRAINT movement_transfer_balance CHECK (
      (kind<>'transfer_out' OR available_before::bigint-available_after=quantity)
      AND (kind<>'transfer_in' OR available_after::bigint-available_before=quantity));
CREATE UNIQUE INDEX stock_transfer_one_movement_per_side ON inventory.movements(transfer_id,kind) WHERE transfer_id IS NOT NULL;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_locations(subject uuid,target_store bigint,target_offer bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'stockId',s.id,'unit',s.unit,
      'availableQty',s.available_qty,'revision',o.revision::text,
      'branches',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'enabled',b.enabled,
            'availableQty',coalesce(bs.available_qty,0)) ORDER BY b.name,b.id),'[]'::jsonb)
          FROM merchants.store_branches b
          LEFT JOIN inventory.stock bs ON bs.parent_stock_id=s.id AND bs.branch_id=b.id
          WHERE b.store_id=o.store_id),
      'lastTransfer',(SELECT t.receipt FROM inventory.branch_transfers t WHERE t.stock_id=s.id
               ORDER BY t.sequence_id DESC LIMIT 1))
    FROM catalog.owner_items o
    JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_offer;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.transfer_branch_stock(subject uuid,target_store bigint,target_offer bigint,
    request_key uuid,branch uuid,flow text,units integer,expected bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; unlocated inventory.stock%ROWTYPE; located inventory.stock%ROWTYPE;
    old_transfer inventory.branch_transfers%ROWTYPE; branch_enabled boolean; dest_name text;
    current_revision bigint; central_after bigint; branch_after bigint; receipt jsonb;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR branch IS NULL
        OR flow IS NULL OR flow NOT IN ('to_branch','from_branch') OR units IS NULL OR units<1 OR expected IS NULL OR expected<1
    THEN RETURN '400'::jsonb; END IF;

    SELECT m.person_id INTO actor FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
    WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT s.* INTO unlocated FROM inventory.stock s
    JOIN catalog.store_items i ON i.stock_id=s.id
    WHERE i.store_id=target_store AND i.id=target_offer AND s.branch_id IS NULL FOR UPDATE OF s;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO old_transfer FROM inventory.branch_transfers WHERE request_id=request_key;
    IF FOUND THEN
        IF (old_transfer.actor_id,old_transfer.store_id,old_transfer.offer_id,old_transfer.branch_id,
            old_transfer.direction,old_transfer.quantity,old_transfer.expected_revision)
           =(actor,target_store,target_offer,branch,flow,units,expected) THEN RETURN old_transfer.receipt; END IF;
        RETURN '409'::jsonb;
    END IF;
    SELECT revision INTO STRICT current_revision FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
    IF current_revision<>expected OR EXISTS (SELECT FROM catalog.store_items
        WHERE stock_id=unlocated.id AND revision=9223372036854775807)
    THEN RETURN '409'::jsonb; END IF;

    SELECT enabled,name INTO branch_enabled,dest_name FROM merchants.store_branches
    WHERE store_id=target_store AND id=branch FOR SHARE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    SELECT * INTO located FROM inventory.stock WHERE parent_stock_id=unlocated.id AND branch_id=branch FOR UPDATE;
    IF flow='to_branch' THEN
        IF NOT branch_enabled THEN RETURN '409'::jsonb; END IF;
        central_after:=unlocated.available_qty::bigint-units;
        branch_after:=coalesce(located.available_qty,0)::bigint+units;
    ELSE
        central_after:=unlocated.available_qty::bigint+units;
        branch_after:=coalesce(located.available_qty,0)::bigint-units;
    END IF;
    IF central_after NOT BETWEEN 0 AND 2147483647 OR branch_after NOT BETWEEN 0 AND 2147483647
    THEN RETURN '409'::jsonb; END IF;

    IF located.id IS NULL THEN
        INSERT INTO inventory.stock(sku_id,unit,available_qty,parent_stock_id,branch_store_id,branch_id)
        VALUES(unlocated.sku_id,unlocated.unit,0,unlocated.id,target_store,branch)
        RETURNING * INTO located;
        INSERT INTO inventory.movements(stock_id,kind,origin,unit,available_after)
        VALUES(located.id,'opening','native',unlocated.unit,0);
    END IF;
    receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,
        'stockId',unlocated.id,'branchId',branch,'branchName',dest_name,'direction',flow,'quantity',units,
        'unit',unlocated.unit,'availableAfter',central_after,'branchAvailableAfter',branch_after,
        'revision',(current_revision+1)::text);
    INSERT INTO inventory.branch_transfers(request_id,actor_id,store_id,offer_id,stock_id,branch_stock_id,
        branch_id,direction,quantity,expected_revision,receipt)
    VALUES(request_key,actor,target_store,target_offer,unlocated.id,located.id,branch,flow,units,expected,receipt);

    UPDATE inventory.stock SET available_qty=central_after WHERE id=unlocated.id;
    UPDATE inventory.stock SET available_qty=branch_after WHERE id=located.id;
    INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,transfer_id)
    VALUES(unlocated.id,CASE WHEN flow='to_branch' THEN 'transfer_out' ELSE 'transfer_in' END,
      'native',unlocated.unit,unlocated.unit,unlocated.available_qty,central_after,units,request_key),
          (located.id,CASE WHEN flow='to_branch' THEN 'transfer_in' ELSE 'transfer_out' END,
      'native',located.unit,located.unit,located.available_qty,branch_after,units,request_key);
    PERFORM catalog.bump_stock_offer_revisions(unlocated.id);
    RETURN receipt;
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION inventory.owner_stock_locations(uuid,bigint,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION inventory.transfer_branch_stock(uuid,bigint,bigint,uuid,uuid,text,integer,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.owner_stock_locations(uuid,bigint,bigint) TO scope_runtime;
GRANT EXECUTE ON FUNCTION inventory.transfer_branch_stock(uuid,bigint,bigint,uuid,uuid,text,integer,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.update_item(
    subject uuid,
    target_store bigint,
    target_item bigint,
    expected bigint,
    item_title text,
    item_unit text,
    item_price bigint,
    item_currency text,
    item_stock integer,
    item_available boolean
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_item catalog.store_items%ROWTYPE;
    current_stock integer;
    current_title text;
BEGIN
    -- Scope the initial stock lock; repeat authorization when locking the offer.
    PERFORM s.id
    FROM inventory.stock s
    JOIN catalog.store_items i ON i.stock_id=s.id
    JOIN merchants.store_owners o ON o.store_id=i.store_id
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=i.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject=subject AND i.store_id=target_store AND i.id=target_item
    FOR UPDATE OF s;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT i.* INTO current_item
    FROM catalog.store_items i
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = i.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND i.store_id = target_store AND i.id = target_item
    FOR UPDATE OF i;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT available_qty INTO STRICT current_stock FROM inventory.stock WHERE id = current_item.stock_id;
    SELECT p.title INTO STRICT current_title
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.products p ON p.id = v.product_id AND p.store_id = v.store_id
    WHERE i.id = target_item;
    IF current_item.revision <> expected THEN
        IF current_item.revision - 1 = expected AND
           (current_title, current_item.unit, current_item.price_minor, current_item.currency, current_stock, current_item.available)
            = (item_title, item_unit, item_price, item_currency, item_stock, item_available)
        THEN
            RETURN current_item.revision;
        END IF;
        RETURN -1;
    END IF;

    -- A shared stock's unit cannot be changed by a single offer editor.
    IF item_unit <> current_item.unit THEN
        IF EXISTS (SELECT FROM catalog.store_items WHERE stock_id=current_item.stock_id AND id<>target_item)
           OR EXISTS (SELECT FROM inventory.stock WHERE parent_stock_id=current_item.stock_id)
           OR EXISTS (SELECT FROM inventory.reservations WHERE stock_id=current_item.stock_id AND state='held')
        THEN RETURN -1; END IF;
    END IF;
    UPDATE catalog.store_items
    SET unit = item_unit,
        price_minor = item_price,
        currency = item_currency,
        available = item_available
    WHERE id = target_item;
    PERFORM catalog.rename_private_product(current_item.sku_id, target_store, item_title);
    PERFORM inventory.recount_available(current_item.stock_id, item_unit, item_stock);
    PERFORM catalog.bump_stock_offer_revisions(current_item.stock_id);
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.save_pickup_branch(subject uuid, target bigint, branch uuid, expected bigint,
    branch_name text, street text, area bigint, requested_enabled boolean, publish_pickup boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE prior merchants.store_branches%ROWTYPE; effective_public boolean;
BEGIN
    IF branch IS NULL OR branch='00000000-0000-0000-0000-000000000000'::uuid OR expected IS NULL OR expected<0 OR
       branch_name IS NULL OR char_length(branch_name) NOT BETWEEN 1 AND 100 OR branch_name<>btrim(branch_name) OR branch_name ~ '[[:cntrl:]]' OR
       street IS NULL OR char_length(street) NOT BETWEEN 1 AND 240 OR street<>btrim(street) OR street ~ '[[:cntrl:]]' OR
       area IS NULL OR requested_enabled IS NULL THEN
        RETURN '400'::jsonb;
    END IF;

    -- Serialize writers for the bounded directory and retain current owner,
    -- grant and merchant admission until the change commits.
    PERFORM 1 FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
    WHERE o.store_id=target AND l.provider_subject=subject
    FOR UPDATE OF o FOR SHARE OF m,l,g;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO prior FROM merchants.store_branches WHERE store_id=target AND id=branch;
    effective_public := coalesce(publish_pickup, prior.pickup_public, false);
    IF FOUND THEN
        IF prior.pickup_public=effective_public AND prior.name=branch_name AND prior.address=street AND prior.service_area_id=area AND prior.enabled=requested_enabled
           AND (prior.revision=expected OR prior.revision-1=expected) THEN
            RETURN (SELECT detail FROM merchants.branch_directory WHERE store_id=target AND id=branch);
        END IF;
        IF prior.revision<>expected OR prior.revision=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
    ELSIF expected<>0 THEN
        RETURN '404'::jsonb;
    ELSIF (SELECT count(*) FROM merchants.store_branches WHERE store_id=target)>=30 THEN
        RETURN '409'::jsonb;
    END IF;

    -- Moving to a new area or switching the branch on requires a currently
    -- active geography. Deactivation and preservation of the saved address
    -- remain possible after an Operator retires its geography.
    IF prior.id IS NOT NULL AND (prior.service_area_id<>area OR prior.address<>street)
       AND EXISTS (SELECT FROM inventory.stock s WHERE s.branch_store_id=target AND s.branch_id=branch
          AND (s.available_qty>0 OR EXISTS (SELECT FROM inventory.reservations r WHERE r.stock_id=s.id AND r.state='held')))
    THEN RETURN '409'::jsonb; END IF;

    IF prior.id IS NULL OR prior.service_area_id<>area OR (requested_enabled AND NOT prior.enabled) OR (effective_public AND NOT prior.pickup_public) THEN
        PERFORM 1 FROM geography.service_areas sa JOIN geography.cities c ON c.id=sa.city_id
        WHERE sa.id=area AND sa.active AND c.active FOR SHARE OF sa,c;
        IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
    END IF;

    IF EXISTS (SELECT FROM merchants.store_branches b
        WHERE b.store_id=target AND b.id<>branch AND b.service_area_id=area AND lower(b.address)=lower(street)) THEN
        RETURN '409'::jsonb;
    END IF;
    INSERT INTO merchants.store_branches (store_id,id,name,address,service_area_id,enabled,pickup_public)
    VALUES (target,branch,branch_name,street,area,requested_enabled,effective_public)
    ON CONFLICT (store_id,id) DO UPDATE SET name=excluded.name,address=excluded.address,
        service_area_id=excluded.service_area_id,enabled=excluded.enabled,pickup_public=excluded.pickup_public,
        revision=store_branches.revision+1;
    RETURN (SELECT detail FROM merchants.branch_directory WHERE store_id=target AND id=branch);
END;
$$;
-- +goose StatementEnd
