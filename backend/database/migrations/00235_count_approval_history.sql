-- +goose Up
-- Every approved count advances the stock movement basis, including zero differences.
CREATE UNIQUE INDEX count_approvals_stock_basis ON inventory.count_approvals
 ((command->>'stock'),((command->>'expected')::bigint) DESC);
-- +goose StatementBegin
CREATE FUNCTION inventory.owner_count_approval_history(subject uuid,target_store bigint,target_offer bigint,
 target_stock uuid,before_basis bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE root uuid; result jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target_stock IS NULL OR (before_basis IS NOT NULL AND before_basis<1) THEN RETURN '400'::jsonb; END IF;
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM inventory.stock WHERE id=target_stock AND
  (id=root OR (parent_stock_id=root AND branch_store_id=target_store))) THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('storeId',target_store,'itemId',target_offer,'stockId',target_stock,
  'entries',coalesce(jsonb_agg(entry ORDER BY basis DESC) FILTER(WHERE n<=20),'[]'::jsonb),
  'next',CASE WHEN count(*)>20 THEN (array_agg(basis ORDER BY basis DESC))[20]::text ELSE NULL END)
 INTO result FROM (
  SELECT (a.command->>'expected')::bigint basis,
   row_number() OVER(ORDER BY (a.command->>'expected')::bigint DESC) n,
   jsonb_build_object('requestId',a.request_id,'expectedMovement',a.command->>'expected',
    'physicalQty',a.command->'physical',
    'expectedQty',((a.receipt->>'availableBefore')::bigint+
      coalesce((a.receipt->>'heldQty')::bigint,(a.receipt->>'held')::bigint))::text,
    'differenceQty',a.receipt->>'differenceQty','reason',a.receipt->>'reason',
    'approvedBy',a.receipt->>'approvedBy','unit',a.receipt->>'unit',
    'lotCount',a.command->'lotCount','lotId',a.command->'lot',
    'lotCode',(SELECT l.code FROM inventory.stock_lots l WHERE l.id=(a.command->>'lot')::uuid),
    'recordedAt',a.recorded_at) entry
  FROM inventory.count_approvals a WHERE a.command->>'stock'=target_stock::text
   AND a.command->>'store'=target_store::text
   AND (before_basis IS NULL OR (a.command->>'expected')::bigint<before_basis)
  ORDER BY (a.command->>'expected')::bigint DESC LIMIT 21
 ) page;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_count_approval_history(uuid,bigint,bigint,uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.owner_count_approval_history(uuid,bigint,bigint,uuid,bigint) TO scope_runtime;
-- +goose Down
-- Preserve recorded approvals and their readback through forward recovery.
