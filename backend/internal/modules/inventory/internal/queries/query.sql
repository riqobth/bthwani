-- name: GetOwnerStockDetail :one
SELECT inventory.owner_stock_detail(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_item)::bigint)::jsonb AS detail;

-- name: GetOwnerStockMovements :one
SELECT inventory.owner_stock_movements(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(before_id)::bigint)::jsonb AS page;

-- name: GetOwnerStockReservations :one
SELECT inventory.owner_stock_reservations(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(before_order)::bigint)::jsonb AS page;

-- name: GetOwnerStockLocations :one
SELECT inventory.owner_stock_locations(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint)::jsonb AS detail;

-- name: TransferOwnerBranchStock :one
SELECT inventory.transfer_branch_stock(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(branch)::uuid,
 sqlc.arg(flow)::text,sqlc.arg(units)::integer,sqlc.arg(expected)::bigint)::jsonb AS receipt;

-- name: ApproveStockCount :one
SELECT inventory.approve_stock_count(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,
 sqlc.narg(branch)::uuid,sqlc.narg(lot)::uuid,sqlc.arg(lot_count)::boolean,
 sqlc.arg(expected)::bigint,sqlc.arg(physical)::integer,sqlc.narg(reason)::text)::jsonb AS result;

-- name: ReceiveStock :one
SELECT inventory.receive_stock(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,
 sqlc.arg(units)::integer,sqlc.arg(reference)::text)::jsonb AS receipt;

-- name: ReceiveBranchStock :one
SELECT inventory.receive_branch_stock(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,
 sqlc.arg(branch)::uuid,sqlc.arg(units)::integer,sqlc.arg(reference)::text)::jsonb AS receipt;

-- name: CreatePurchaseOrder :one
SELECT inventory.create_purchase_order(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(supplier)::text,sqlc.arg(units)::integer)::jsonb AS result;

-- name: PurchaseOrderPage :one
SELECT inventory.purchase_order_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.narg(before_id)::uuid)::jsonb AS result;

-- name: ReceivePurchaseOrder :one
SELECT inventory.receive_purchase_order(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_offer)::bigint,
 sqlc.arg(order_key)::uuid,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,sqlc.narg(branch)::uuid,
 sqlc.arg(units)::integer,sqlc.arg(reference)::text)::jsonb AS result;

-- name: StockShipmentPage :one
SELECT inventory.shipment_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.narg(before_id)::uuid)::jsonb AS result;

-- name: StockShipmentEvents :one
SELECT inventory.shipment_events(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(shipment)::uuid,sqlc.narg(before_id)::uuid)::jsonb AS result;

-- name: CreateSupplier :one
SELECT inventory.create_supplier(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(name)::text)::jsonb AS result;

-- name: SupplierPage :one
SELECT inventory.supplier_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.narg(after_id)::uuid)::jsonb AS result;

-- name: SetSupplierActive :one
SELECT inventory.set_supplier_active(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(supplier)::uuid,
 sqlc.arg(expected)::bigint,sqlc.arg(enabled)::boolean)::jsonb AS result;

-- name: CreateSupplierPurchase :one
SELECT inventory.create_supplier_purchase(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_offer)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(supplier)::uuid,sqlc.arg(name)::text,sqlc.arg(units)::integer)::jsonb AS result;

-- name: CreatePurchaseBatch :one
SELECT inventory.create_purchase_batch(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(supplier)::uuid,sqlc.arg(lines)::jsonb)::jsonb AS batch;

-- name: PurchaseBatchPage :one
SELECT inventory.purchase_batch_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(before_id)::uuid)::jsonb AS batches;

-- name: ReceivePurchaseLot :one
SELECT inventory.receive_purchase_lot(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_offer)::bigint,
 sqlc.arg(order_key)::uuid,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,sqlc.narg(branch)::uuid,
 sqlc.arg(units)::integer,sqlc.arg(reference)::text,sqlc.arg(lot_code)::text,sqlc.narg(expires_on)::date)::jsonb AS receipt;

-- name: PurchaseLotPage :one
SELECT inventory.purchase_lot_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.narg(before_id)::uuid)::jsonb AS lots;

-- name: CancelPurchaseOrder :one
SELECT inventory.cancel_purchase_order(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(order_key)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(target_stock)::uuid,sqlc.arg(expected_units)::integer)::jsonb AS cancellation;

-- name: RejectPurchaseDelivery :one
SELECT inventory.reject_purchase_delivery(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(order_key)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(target_stock)::uuid,sqlc.arg(units)::integer,sqlc.arg(reference)::text,sqlc.arg(reason)::text)::jsonb AS rejection;

-- name: PurchaseRejectionPage :one
SELECT inventory.purchase_rejection_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(order_key)::uuid,sqlc.narg(before_key)::uuid)::jsonb AS rejections;

-- name: PurchaseLotSearch :one
SELECT inventory.purchase_lot_search(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(code)::text,sqlc.narg(before_id)::uuid)::jsonb AS lots;

-- name: OwnerStockLotPage :one
SELECT inventory.owner_stock_lot_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.narg(before_id)::uuid)::jsonb AS lots;

-- name: AdjustStockLot :one
SELECT inventory.adjust_stock_lot(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,sqlc.arg(lot)::uuid,
 sqlc.arg(expected)::integer,sqlc.arg(units)::integer,sqlc.arg(reason)::text)::jsonb AS receipt;

-- name: OwnerOrderStockReview :one
SELECT inventory.owner_order_stock_review(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_order)::bigint, sqlc.narg(after_id)::uuid)::jsonb AS review;

-- name: OwnerBundleAvailability :one
SELECT inventory.owner_bundle_availability_at_location(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(items)::bigint[],sqlc.arg(units)::integer[],sqlc.narg(branch)::uuid)::jsonb AS result;

-- name: AssembleBundle :one
SELECT inventory.assemble_bundle_at_location(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(recipe)::uuid,sqlc.arg(output_item)::bigint,sqlc.arg(bundles)::integer,sqlc.narg(output_code)::text,sqlc.narg(branch)::uuid)::jsonb AS result;

-- name: OwnerBundleAssembly :one
SELECT inventory.owner_bundle_assembly(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid)::jsonb AS result;

-- name: OwnerShipmentExpiryReview :one
SELECT inventory.owner_shipment_expiry_review(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(shipment)::uuid,sqlc.narg(after_id)::uuid)::jsonb AS result;

-- name: RecordStockShipmentLot :one
SELECT inventory.record_stock_shipment_lot(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.narg(shipment_key)::uuid,
 sqlc.narg(stock)::uuid,sqlc.narg(branch)::uuid,sqlc.arg(action)::text,sqlc.arg(units)::integer,
 sqlc.arg(reference)::text,sqlc.narg(lot)::uuid,sqlc.arg(untracked)::boolean)::jsonb AS result;

-- name: OwnerShipmentLotPage :one
SELECT inventory.owner_shipment_lot_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(shipment)::uuid,sqlc.narg(after_id)::uuid)::jsonb AS result;

-- name: OwnerLotCountPage :one
SELECT inventory.owner_lot_count_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(stock)::uuid,sqlc.narg(after_id)::uuid)::jsonb AS result;

-- name: ReplenishmentEvidence :one
SELECT inventory.replenishment_evidence(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint)::jsonb AS result;

-- name: CreateReviewedPurchase :one
SELECT inventory.create_reviewed_purchase(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(supplier)::uuid,
 sqlc.arg(supplier_name)::text,sqlc.arg(units)::integer,sqlc.arg(expected_stock)::uuid,
 sqlc.arg(expected_epoch)::bigint)::jsonb AS result;

-- name: OwnerCountApprovalHistory :one
SELECT inventory.owner_count_approval_history(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(stock)::uuid,sqlc.narg(before_basis)::bigint)::jsonb AS result;

-- name: PurchaseReceiptPage :one
SELECT inventory.purchase_receipt_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(order_key)::uuid,sqlc.narg(before_key)::uuid)::jsonb AS receipts;

-- name: MeasuredStockLocations :one
SELECT inventory.measured_stock_locations(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint)::jsonb AS result;

-- name: CreateMeasuredPurchase :one
SELECT inventory.create_measured_purchase(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(kind)::text,sqlc.arg(request_key)::uuid,
 sqlc.arg(supplier)::uuid,sqlc.arg(supplier_name)::text,sqlc.arg(units)::integer,
 sqlc.arg(stock)::uuid,sqlc.arg(epoch)::bigint)::jsonb AS result;

-- name: ReceiveMeasuredPurchase :one
SELECT inventory.receive_measured_purchase(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(kind)::text,sqlc.arg(order_key)::uuid,
 sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,sqlc.narg(branch)::uuid,sqlc.arg(units)::integer,
 sqlc.arg(reference)::text,sqlc.narg(code)::text,sqlc.narg(expiry)::date)::jsonb AS result;

-- name: CancelMeasuredPurchase :one
SELECT inventory.cancel_measured_purchase(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(kind)::text,sqlc.arg(order_key)::uuid,
 sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,sqlc.arg(units)::integer)::jsonb AS result;

-- name: RejectMeasuredPurchase :one
SELECT inventory.reject_measured_purchase(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(kind)::text,sqlc.arg(order_key)::uuid,
 sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,sqlc.arg(units)::integer,
 sqlc.arg(reference)::text,sqlc.arg(reason)::text)::jsonb AS result;

-- name: MeasuredPurchasePage :one
SELECT inventory.measured_purchase_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(kind)::text,sqlc.arg(view_name)::text,
 sqlc.narg(order_key)::uuid,sqlc.narg(before_id)::uuid)::jsonb AS result;

-- name: ReceiveMeasuredStock :one
SELECT inventory.receive_measured_stock(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(kind)::text,sqlc.arg(request_key)::uuid,
 sqlc.arg(stock)::uuid,sqlc.arg(units)::integer,sqlc.arg(reference)::text)::jsonb AS result;

-- name: ReceiveMeasuredLot :one
SELECT inventory.receive_measured_lot(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(kind)::text,sqlc.arg(request_key)::uuid,
 sqlc.arg(stock)::uuid,sqlc.arg(units)::integer,sqlc.arg(reference)::text,
 sqlc.arg(code)::text,sqlc.narg(expiry)::date)::jsonb AS result;

-- name: TransferMeasuredBranchStock :one
SELECT inventory.transfer_measured_branch_stock(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(kind)::text,sqlc.arg(request_key)::uuid,
 sqlc.arg(branch)::uuid,sqlc.arg(flow)::text,sqlc.arg(units)::integer,sqlc.arg(expected)::bigint)::jsonb AS result;

-- name: AdjustMeasuredStockLot :one
SELECT inventory.adjust_measured_stock_lot(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(kind)::text,sqlc.arg(request_key)::uuid,
 sqlc.arg(stock)::uuid,sqlc.arg(lot)::uuid,sqlc.arg(expected)::integer,
 sqlc.arg(units)::integer,sqlc.arg(reason)::text)::jsonb AS result;

-- name: ApproveMeasuredStockCount :one
SELECT inventory.approve_measured_stock_count(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(kind)::text,sqlc.arg(request_key)::uuid,
 sqlc.arg(stock)::uuid,sqlc.narg(branch)::uuid,sqlc.narg(lot)::uuid,sqlc.arg(lot_count)::boolean,
 sqlc.arg(expected)::bigint,sqlc.arg(physical)::integer,sqlc.arg(reason)::text)::jsonb AS result;

-- name: OwnerReorderLocations :one
SELECT inventory.owner_reorder_locations(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(item_id)::bigint,sqlc.narg(after_id)::uuid)::jsonb AS result;

-- name: OwnerReorderThreshold :one
SELECT inventory.owner_reorder_threshold(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(item_id)::bigint,sqlc.arg(stock_id)::uuid,NULL::bigint,NULL::text,NULL::integer,false)::jsonb AS result;

-- name: SetOwnerReorderThreshold :one
SELECT inventory.owner_reorder_threshold(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(item_id)::bigint,sqlc.arg(stock_id)::uuid,sqlc.arg(expected)::bigint,
 sqlc.arg(unit)::text,sqlc.narg(threshold)::integer,true)::jsonb AS result;

-- name: ListShipmentDiscrepancies :one
SELECT inventory.list_shipment_discrepancies(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(shipment)::uuid,sqlc.narg(before_id)::uuid)::jsonb AS result;

-- name: ReportShipmentDiscrepancy :one
SELECT inventory.report_shipment_discrepancy(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(shipment)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(kind)::text,sqlc.arg(units)::integer,sqlc.arg(reason)::text,
 sqlc.narg(lot)::uuid,sqlc.arg(untracked)::boolean)::jsonb AS result;

-- name: ReviewShipmentDiscrepancy :one
SELECT inventory.review_shipment_discrepancy(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(shipment)::uuid,sqlc.arg(discrepancy_id)::uuid,
 sqlc.arg(request_key)::uuid,sqlc.arg(decision)::text,sqlc.arg(review_note)::text)::jsonb AS result;

-- name: StopUnsafeLot :one
SELECT inventory.stop_unsafe_lot(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(lot)::uuid,sqlc.arg(reason)::text)::jsonb AS receipt;
