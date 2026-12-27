-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.transfer_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_branch_stock_transfer(subject,target_store,target_offer,request_key,branch,flow,units,expected);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.transfer_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.transfer_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.apply_branch_stock_transfer(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION inventory.apply_branch_stock_transfer(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.transfer_measured_branch_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, branch uuid, flow text, units integer, expected bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_branch_stock_transfer(subject,target_store,target_offer,request_key,branch,flow,units,expected);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.transfer_measured_branch_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, branch uuid, flow text, units integer, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.transfer_measured_branch_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, branch uuid, flow text, units integer, expected bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.transfer_stock_lots() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE t inventory.branch_transfers%ROWTYPE; destination uuid; lots jsonb;
BEGIN
 IF NEW.kind<>'transfer_out' OR NEW.transfer_id IS NULL THEN RETURN NEW; END IF;
 SELECT * INTO STRICT t FROM inventory.branch_transfers WHERE request_id=NEW.transfer_id;
 destination:=CASE WHEN t.direction='to_branch' THEN t.branch_stock_id ELSE t.stock_id END;
 lots:=inventory.take_stock_lots(NEW.stock_id,NEW.quantity,NEW.available_before,true);
 PERFORM inventory.put_stock_lots(destination,lots);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.transfer_stock_lots() FROM PUBLIC;
