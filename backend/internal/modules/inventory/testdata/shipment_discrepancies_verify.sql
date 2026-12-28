-- All changes are rolled back after verification.
BEGIN;
INSERT INTO identity.identity_links(provider_subject, person_id)
 VALUES('00000000-0000-4000-8000-000000902002', 902002);
INSERT INTO identity.store_access_grants(person_id, store_id)
 VALUES(902002, 902002);
INSERT INTO merchants.store_branches(store_id, id, name, address, service_area_id, enabled)
 VALUES(902002, '00000000-0000-4000-8000-000000906010', 'Discrepancy Branch', 'Address', 902002, true);
UPDATE inventory.stock SET available_qty = 20
 WHERE id = '00000000-0000-4000-8000-000000902006';

DO $test$
DECLARE
 actor uuid := '00000000-0000-4000-8000-000000902002';
 other uuid := '00000000-0000-4000-8000-000000902001';
 root uuid := '00000000-0000-4000-8000-000000902006';
 branch uuid := '00000000-0000-4000-8000-000000906010';
 ship_id uuid := '00000000-0000-4000-8000-000000906100';
 disc_damaged uuid := '00000000-0000-4000-8000-000000906101';
 disc_short uuid := '00000000-0000-4000-8000-000000906102';
 disc_over uuid := '00000000-0000-4000-8000-000000906103';
 rev_damaged uuid := '00000000-0000-4000-8000-000000906201';
 rev_short uuid := '00000000-0000-4000-8000-000000906202';
 rev_over uuid := '00000000-0000-4000-8000-000000906203';
 shipped jsonb;
 d1 jsonb; d1_replay jsonb; d2 jsonb; d3 jsonb;
 r1 jsonb; r1_replay jsonb; r2 jsonb; r3 jsonb;
 listed jsonb;
 lost_qty integer; branch_qty integer; mov_count bigint;
BEGIN
 IF has_table_privilege('scope_runtime', 'inventory.stock_shipment_discrepancies', 'SELECT')
  OR has_table_privilege('scope_runtime', 'inventory.stock_shipment_discrepancies', 'INSERT')
  OR has_function_privilege('scope_runtime', 'inventory.shipment_discrepancy_json(inventory.stock_shipment_discrepancies)', 'EXECUTE')
 THEN
  RAISE EXCEPTION 'Private shipment discrepancy state exposed';
 END IF;

 shipped := inventory.record_stock_shipment_lot(
  actor, 902002, 902002, ship_id, NULL, root, branch, 'dispatch', 10, 'DISP-VERIFY-1', NULL, false
 );
 IF shipped->>'id' IS DISTINCT FROM ship_id::text OR (shipped->>'quantity')::integer IS DISTINCT FROM 10 THEN
  RAISE EXCEPTION 'Dispatch failed: %', shipped;
 END IF;

 -- Unauthorized actor denied
 IF inventory.list_shipment_discrepancies(other, 902002, 902002, ship_id, NULL) IS DISTINCT FROM '404'::jsonb
  OR inventory.report_shipment_discrepancy(other, 902002, 902002, ship_id, disc_damaged, 'damaged', 2, 'Crushed box', NULL, false) IS DISTINCT FROM '404'::jsonb
 THEN
  RAISE EXCEPTION 'Unauthorized discrepancy access allowed';
 END IF;

 -- Invalid kind / lot on over
 IF inventory.report_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_damaged, 'invalid', 1, 'Bad kind', NULL, false) IS DISTINCT FROM '400'::jsonb
  OR inventory.report_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_over, 'over', 1, 'Over with untracked', NULL, true) IS DISTINCT FROM '400'::jsonb
 THEN
  RAISE EXCEPTION 'Invalid discrepancy input accepted';
 END IF;

 -- Ambiguous shortage without lot/untracked rejected when shipment mixes tracked lots and untracked units
 IF inventory.report_shipment_discrepancy(actor, 902002, 902002, ship_id, '00000000-0000-4000-8000-000000906199', 'damaged', 2, 'Ambiguous lot', NULL, false) IS DISTINCT FROM '409'::jsonb THEN
  RAISE EXCEPTION 'Ambiguous lot shortage report was allowed';
 END IF;

 -- Report damaged (explicit tracked lot), short (explicit untracked), and over
 d1 := inventory.report_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_damaged, 'damaged', 2, 'Crushed box', '00000000-0000-4000-8000-000000902009', false);
 d1_replay := inventory.report_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_damaged, 'damaged', 2, 'Crushed box', '00000000-0000-4000-8000-000000902009', false);
 IF jsonb_typeof(d1) IS DISTINCT FROM 'object' OR d1 IS DISTINCT FROM d1_replay OR d1->>'status' IS DISTINCT FROM 'pending_review' OR d1->>'kind' IS DISTINCT FROM 'damaged' OR d1->>'lotId' IS DISTINCT FROM '00000000-0000-4000-8000-000000902009' THEN
  RAISE EXCEPTION 'Damaged report or replay failed: % / replay=%', d1, d1_replay;
 END IF;
 IF inventory.report_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_damaged, 'damaged', 3, 'Crushed box', '00000000-0000-4000-8000-000000902009', false) IS DISTINCT FROM '409'::jsonb THEN
  RAISE EXCEPTION 'Conflicting report quantity was not rejected';
 END IF;
 IF inventory.report_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_damaged, 'short', 2, 'Different kind', '00000000-0000-4000-8000-000000902009', false) IS DISTINCT FROM '409'::jsonb THEN
  RAISE EXCEPTION 'Conflicting report replay was not rejected';
 END IF;

 d2 := inventory.report_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_short, 'short', 3, 'Missing carton', NULL, true);
 d3 := inventory.report_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_over, 'over', 4, 'Extra units counted', NULL, false);
 IF jsonb_typeof(d2) IS DISTINCT FROM 'object' OR d2->>'kind' IS DISTINCT FROM 'short' OR (d2->>'untracked')::boolean IS DISTINCT FROM true OR jsonb_typeof(d3) IS DISTINCT FROM 'object' OR d3->>'kind' IS DISTINCT FROM 'over' THEN
  RAISE EXCEPTION 'Short or over report failed: % / %', d2, d3;
 END IF;

 -- Pending shortage reservation prevents exceeding remaining (10 - 2 - 3 = 5 left)
 IF inventory.report_shipment_discrepancy(actor, 902002, 902002, ship_id, '00000000-0000-4000-8000-000000906109', 'short', 6, 'Too many', NULL, true) IS DISTINCT FROM '409'::jsonb THEN
  RAISE EXCEPTION 'Over-reporting pending shortage was allowed';
 END IF;

 listed := inventory.list_shipment_discrepancies(actor, 902002, 902002, ship_id, NULL);
 IF jsonb_array_length(listed) IS DISTINCT FROM 3 THEN
  RAISE EXCEPTION 'Expected 3 discrepancies, got %', listed;
 END IF;

 -- Unauthorized actor cannot review
 IF inventory.review_shipment_discrepancy(other, 902002, 902002, ship_id, disc_damaged, rev_damaged, 'approve', 'Unauthorized') IS DISTINCT FROM '404'::jsonb THEN
  RAISE EXCEPTION 'Unauthorized review allowed';
 END IF;

 -- Approve damaged -> increments lost, writes shipment_event
 r1 := inventory.review_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_damaged, rev_damaged, 'approve', 'Confirmed damaged');
 r1_replay := inventory.review_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_damaged, rev_damaged, 'approve', 'Confirmed damaged');
 IF jsonb_typeof(r1) IS DISTINCT FROM 'object' OR r1 IS DISTINCT FROM r1_replay OR r1->>'status' IS DISTINCT FROM 'approved' OR r1->>'shipmentEventId' IS DISTINCT FROM rev_damaged::text OR r1->>'reviewedBy' IS DISTINCT FROM '902002' THEN
  RAISE EXCEPTION 'Damaged approval or replay failed: %', r1;
 END IF;
 IF inventory.review_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_damaged, rev_damaged, 'reject', 'Confirmed damaged') IS DISTINCT FROM '409'::jsonb
  OR inventory.review_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_damaged, rev_damaged, 'approve', 'Changed note') IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Conflicting review intent was not rejected'; END IF;
 SELECT lost INTO lost_qty FROM inventory.stock_shipments WHERE id = ship_id;
 IF lost_qty IS DISTINCT FROM 2 THEN
  RAISE EXCEPTION 'Expected lost=2 after damaged approval, got %', lost_qty;
 END IF;
 IF (SELECT quantity FROM inventory.shipment_lot_balances WHERE shipment_id = ship_id AND lot_id = '00000000-0000-4000-8000-000000902009') IS DISTINCT FROM 1 THEN
  RAISE EXCEPTION 'Expected shipment_lot_balances quantity=1 after damaged lot approval';
 END IF;

 -- Reject short -> leaves lost=2 and blocks re-review
 r2 := inventory.review_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_short, rev_short, 'reject', 'Found at dock');
 IF jsonb_typeof(r2) IS DISTINCT FROM 'object' OR r2->>'status' IS DISTINCT FROM 'rejected' OR r2->>'shipmentEventId' IS NOT NULL THEN
  RAISE EXCEPTION 'Short rejection failed: %', r2;
 END IF;
 IF inventory.review_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_short, '00000000-0000-4000-8000-000000906299', 'approve', 'Retry') IS DISTINCT FROM '409'::jsonb THEN
  RAISE EXCEPTION 'Re-review of rejected discrepancy was allowed';
 END IF;
 SELECT lost INTO lost_qty FROM inventory.stock_shipments WHERE id = ship_id;
 IF lost_qty IS DISTINCT FROM 2 THEN
  RAISE EXCEPTION 'Expected lost=2 after short rejection, got %', lost_qty;
 END IF;

 -- Approve over -> credits destination branch stock, records transfer_in movement, does not violate stock_shipments_check
 r3 := inventory.review_shipment_discrepancy(actor, 902002, 902002, ship_id, disc_over, rev_over, 'approve', 'Verified extra units');
 IF jsonb_typeof(r3) IS DISTINCT FROM 'object' OR r3->>'status' IS DISTINCT FROM 'approved' OR r3->>'movementId' IS NULL OR r3->>'shipmentEventId' IS NOT NULL THEN
  RAISE EXCEPTION 'Over approval failed: %', r3;
 END IF;
 SELECT available_qty INTO branch_qty FROM inventory.stock WHERE parent_stock_id = root AND branch_id = branch;
 IF branch_qty IS DISTINCT FROM 4 THEN
  RAISE EXCEPTION 'Expected branch available_qty=4, got %', branch_qty;
 END IF;
 SELECT count(*) INTO mov_count FROM inventory.movements
  WHERE id = (r3->>'movementId')::bigint AND kind = 'transfer_in' AND quantity = 4;
 IF mov_count IS DISTINCT FROM 1 THEN
  RAISE EXCEPTION 'Expected transfer_in movement for over approval';
 END IF;

 -- Revoked grant denied immediately
 UPDATE identity.store_access_grants SET revoked_at = clock_timestamp() WHERE person_id = 902002 AND store_id = 902002;
 IF inventory.list_shipment_discrepancies(actor, 902002, 902002, ship_id, NULL) IS DISTINCT FROM '404'::jsonb THEN
  RAISE EXCEPTION 'Revoked grant still allowed discrepancy read';
 END IF;
END;
$test$;
ROLLBACK;
