-- +goose Up
-- Physical transfers may include expired stock, but eligible lots move first.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.take_stock_lots(stock uuid,units integer,original integer,allow_expired boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE entry record; tracked bigint; untracked bigint; remaining integer:=units; take integer; result jsonb:='[]'::jsonb; today date:=timezone('Asia/Aden',clock_timestamp())::date;
BEGIN
 SELECT coalesce(sum(b.quantity::bigint),0) INTO tracked FROM inventory.stock_lot_balances b WHERE b.stock_id=stock;
 IF units<1 OR original<0 OR tracked>original THEN RAISE EXCEPTION 'inconsistent lot balance' USING ERRCODE='40001'; END IF;
 untracked:=original-tracked;
 FOR entry IN SELECT b.lot_id,b.quantity,l.expires_on FROM inventory.stock_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.stock_id=stock AND b.quantity>0
   AND (allow_expired OR l.expires_on IS NULL OR l.expires_on>=today)
  ORDER BY coalesce(l.expires_on<today,false),l.expires_on ASC NULLS LAST,l.id
 LOOP
  EXIT WHEN remaining=0;
  -- Untracked stock is saleable under the existing stock model. Use it
  -- before moving expired lots, while retaining tracked FEFO priority.
  IF entry.expires_on<today AND untracked>0 THEN
   remaining:=greatest(0,remaining-untracked);
   untracked:=0;
   EXIT WHEN remaining=0;
  END IF;
  take:=least(remaining,entry.quantity);
  UPDATE inventory.stock_lot_balances SET quantity=quantity-take WHERE stock_id=stock AND lot_id=entry.lot_id;
  result:=result||jsonb_build_array(jsonb_build_object('lotId',entry.lot_id,'quantity',take));
  remaining:=remaining-take;
 END LOOP;
 IF remaining>untracked THEN RAISE EXCEPTION 'insufficient eligible stock' USING ERRCODE='40001'; END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose Down
-- Preserve allocation evidence through forward recovery.
