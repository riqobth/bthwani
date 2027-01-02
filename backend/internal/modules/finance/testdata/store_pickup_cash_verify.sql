-- Synthetic fixture exercises the Finance command independently of checkout activation.
BEGIN;
DO $$
DECLARE ord bigint; shop bigint; owner uuid; curr text; total bigint; ver uuid:=gen_random_uuid();
 req uuid:=gen_random_uuid(); fee bigint; result bigint;
BEGIN
 SELECT o.id,o.store_id,o.currency,o.total_minor INTO STRICT ord,shop,curr,total
 FROM commerce.orders o JOIN merchants.store_drafts d ON d.store_id=o.store_id
 WHERE d.original_name='مخبز التجربة' AND o.total_minor>0 ORDER BY o.id LIMIT 1;
 SELECT request_id INTO req FROM commerce.orders WHERE id=ord;
 SELECT provider_subject INTO STRICT owner FROM identity.identity_links WHERE person_id=1;
 -- Replace only the disposable fixture's captured terms.
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(ver,shop,curr,500,'order_total','store','cash','truncate_minor',tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
 UPDATE finance.order_commission_terms SET agreement_version_id=ver,source='preview_agreement',commission_bps=500 WHERE order_id=ord;
 UPDATE commerce.orders SET handover_method='pickup',delivery_source=NULL,delivery_service_area_id=NULL,delivery_city_name=NULL,delivery_service_area_name=NULL,delivery_address=NULL,recipient_name=NULL,status='pending' WHERE id=ord;
 INSERT INTO finance.order_tenders(order_id,mode) VALUES(ord,'cash') ON CONFLICT DO NOTHING;
 PERFORM set_config('session_replication_role','origin',true);
 IF NOT finance.order_acceptance_ready(ord) THEN RAISE EXCEPTION 'Pickup not eligible for acceptance'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE commerce.orders SET status='ready' WHERE id=ord;
 PERFORM set_config('session_replication_role','origin',true);
 IF finance.record_store_pickup_cash(gen_random_uuid(),shop,ord,req)<>0 THEN RAISE EXCEPTION 'Unauthorized collection'; END IF;
 SELECT commerce.transition_store_order(owner,shop,ord,(SELECT revision FROM commerce.orders WHERE id=ord),'complete') INTO result;
 IF result<=0 THEN RAISE EXCEPTION 'Completion failed: %',result; END IF;
 result:=ord;
 IF result<>ord THEN RAISE EXCEPTION 'Collection rejected: %',result; END IF;
 IF finance.record_store_pickup_cash(owner,shop,ord,req)<>ord OR
  finance.record_store_pickup_cash(owner,shop,ord,gen_random_uuid())<>-1 THEN RAISE EXCEPTION 'Collection replay failed'; END IF;
 fee:=trunc(total::numeric*500/10000)::bigint;
 IF NOT EXISTS(SELECT FROM finance.store_pickup_cash_receipts WHERE order_id=ord AND commission_minor=fee)
 THEN RAISE EXCEPTION 'Missing receipt'; END IF;
 IF fee>0 AND (SELECT coalesce(sum(p.amount_minor),0) FROM finance.postings p
  JOIN finance.store_pickup_cash_receipts r ON r.entry_id=p.entry_id WHERE r.order_id=ord)<>0
 THEN RAISE EXCEPTION 'Unbalanced commission'; END IF;
END $$;
ROLLBACK;
