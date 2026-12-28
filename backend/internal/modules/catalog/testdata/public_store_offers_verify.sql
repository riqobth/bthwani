-- The checkout fixture provides a published Store, Customer and central stock.
BEGIN;
SET LOCAL session_replication_role=replica;
UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000902006';
DELETE FROM inventory.stock_lot_balances WHERE stock_id='00000000-0000-4000-8000-000000902006';
INSERT INTO merchants.store_branches(store_id,id,name,address,service_area_id,enabled,pickup_public)
 VALUES (902002,'00000000-0000-4000-8000-000000905010','Pickup','Address',902002,true,true);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty,parent_stock_id,branch_store_id,branch_id)
 VALUES ('00000000-0000-4000-8000-000000905011','00000000-0000-4000-8000-000000902005','unit',5,
 '00000000-0000-4000-8000-000000902006',902002,'00000000-0000-4000-8000-000000905010');
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE offer jsonb; favorite jsonb;
BEGIN
 UPDATE merchants.store_drafts SET marketplace_consent=false WHERE store_id=902002;
 offer:=catalog.public_catalogue_lookup(902002,ARRAY[902002::bigint])->0;
 IF offer IS NULL OR (offer->>'stockQty')::integer<>5 OR (offer->>'centralStockQty')::integer<>0 THEN
  RAISE EXCEPTION 'Branch-only offer is missing: %',offer;
 END IF;
 IF (SELECT p.offer FROM catalog.public_store_items p WHERE p.id=902002) IS DISTINCT FROM offer OR
    (SELECT entry FROM jsonb_array_elements(catalog.public_catalogue(902002)) entry
     WHERE (entry->>'id')::bigint=902002) IS DISTINCT FROM offer OR
    (SELECT entry FROM jsonb_array_elements(catalog.public_gtin_catalogue(902002,'04006381333931')) entry
     WHERE (entry->>'id')::bigint=902002) IS DISTINCT FROM offer OR
    (SELECT entry FROM jsonb_array_elements(catalog.search_public_store_catalogue(902002,offer->>'title')) entry
     WHERE (entry->>'id')::bigint=902002) IS DISTINCT FROM offer THEN
  RAISE EXCEPTION 'Public offer projections disagree';
 END IF;
 IF EXISTS(SELECT FROM jsonb_array_elements(catalog.discovery_barcode_offers('04006381333931',0)) entry
  WHERE (entry->>'id')::bigint=902002) THEN
  RAISE EXCEPTION 'Store excluded from discovery still appears in barcode results';
 END IF;
 UPDATE merchants.store_drafts SET marketplace_consent=true WHERE store_id=902002;
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(catalog.discovery_barcode_offers('04006381333931',0)) entry
  WHERE entry=offer) OR NOT EXISTS(SELECT FROM jsonb_array_elements(catalog.discovery_search_offers(offer->>'title',0)) entry
  WHERE entry=offer) THEN
  RAISE EXCEPTION 'Discovery does not return the same branch-only offer';
 END IF;
 UPDATE merchants.store_drafts SET marketplace_consent=false WHERE store_id=902002;
 favorite:=discovery.offer_favorite_state('00000000-0000-4000-8000-000000902001',902002,true);
 IF favorite->>'saved' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Branch-only offer cannot be saved: %',favorite;
 END IF;
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(discovery.select_offer_favorites(
  '00000000-0000-4000-8000-000000902001',NULL,NULL,902002)->'items') entry
  WHERE (entry->>'itemId')::bigint=902002) THEN
  RAISE EXCEPTION 'Branch-only favorite cannot be read';
 END IF;
 UPDATE merchants.store_branches SET pickup_public=false WHERE store_id=902002;
 IF EXISTS(SELECT FROM catalog.public_store_items WHERE id=902002) THEN
  RAISE EXCEPTION 'Non-public branch exposes an offer';
 END IF;
END;
$test$;
-- Image visibility follows the same saleable stock projection as the offer.
SET LOCAL session_replication_role=replica;
UPDATE inventory.stock SET available_qty=5 WHERE id='00000000-0000-4000-8000-000000902006';
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
 VALUES ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000902008',5);
SET LOCAL session_replication_role=origin;
DO $test$
BEGIN
 IF catalog.public_image_visible(902002,902002) OR
    EXISTS(SELECT FROM catalog.public_store_items WHERE id=902002) THEN
  RAISE EXCEPTION 'Expired stock exposes an offer image';
 END IF;
END;
$test$;
SET LOCAL session_replication_role=replica;
UPDATE inventory.stock_lot_balances SET quantity=0
 WHERE stock_id='00000000-0000-4000-8000-000000902006' AND lot_id='00000000-0000-4000-8000-000000902008';
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
 VALUES ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000902009',5);
SET LOCAL session_replication_role=origin;
DO $test$
BEGIN
 IF NOT catalog.public_image_visible(902002,902002) THEN
  RAISE EXCEPTION 'Saleable stock does not expose its offer image';
 END IF;
END;
$test$;
ROLLBACK;
