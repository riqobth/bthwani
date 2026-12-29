-- Disposable isolated database only. Seed unrelated identity/store dependencies
-- without constructing the entire product journey. Refunds run with triggers enabled.
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (900101),(900102),(900103);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000000101',900101),
       ('00000000-0000-4000-8000-000000000102',900102);
INSERT INTO operators.operators(id,person_id,state) VALUES (900101,900101,'active');
INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES (900101);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (900103,900103,'active');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (900104,900103);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
SELECT n,('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,900102,900104,'completed','USD',400
FROM generate_series(900101,900104) n;
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
SELECT n,n,'Synthetic item','unit',100,4,400,
 '00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000022'
FROM generate_series(900101,900104) n;
INSERT INTO commerce.after_delivery_reviews(order_id,reason)
SELECT n,'damaged_item' FROM generate_series(900101,900104) n;
INSERT INTO commerce.return_inspections(order_id,item_id,quantity,received_at,received_by,condition,inspected_at,inspected_by)
SELECT n,n,CASE WHEN n=900102 THEN 4 ELSE 2 END,'2026-01-01 00:00Z',900101,
 'apparently_intact','2026-01-02 00:00Z',900101 FROM generate_series(900101,900104) n;
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
VALUES ('00000000-0000-4000-8000-000000000100',900104,'USD',1250,'order_total','platform','wallet','truncate_minor',
 tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
VALUES ('00000000-0000-4000-8000-000000000100',900104,'USD',tstzrange('2020-01-01','2100-01-01','[)'),900101,
 '00000000-0000-4000-8000-000000000100');
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source,agreement_version_id)
SELECT n,1250,'preview_agreement','00000000-0000-4000-8000-000000000100' FROM generate_series(900101,900104) n;
INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor) VALUES
 (900101,'customer',900102,'available','USD',0),
 (900102,'merchant',900103,'available','USD',1400),
 (900103,'platform',0,'escrow','USD',0),
 (900104,'platform',0,'revenue','USD',200);
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor,settled_commission_bps)
SELECT n*10+1,'order_hold:'||n,'order_hold',n,'USD',400,NULL FROM generate_series(900101,900104) n
UNION ALL
SELECT n*10+2,'order_settle:'||n,'order_settle',n,'USD',400,1250 FROM generate_series(900101,900104) n;
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
SELECT n*10+1,900101,-400 FROM generate_series(900101,900104) n UNION ALL
SELECT n*10+1,900103,400 FROM generate_series(900101,900104) n UNION ALL
SELECT n*10+2,900103,-400 FROM generate_series(900101,900104) n UNION ALL
SELECT n*10+2,900102,350 FROM generate_series(900101,900104) n UNION ALL
SELECT n*10+2,900104,50 FROM generate_series(900101,900104) n;
INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
VALUES ('00000000-0000-4000-8000-000000000301',900104,900102,1,400,'USD',9001041);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
VALUES (900105,'00000000-0000-4000-8000-000000000105',900102,900104,'cancelled','USD',400);
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor)
VALUES (9001051,'order_hold:900105','order_hold',900105,'USD',400),
       (9001052,'order_release:900105','order_release',900105,'USD',400);
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
VALUES (9001051,900101,-400),(9001051,900103,400),(9001052,900101,400),(9001052,900103,-400);
INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
VALUES ('00000000-0000-4000-8000-000000000305',900105,900102,1,400,'USD',9001051);
-- Cash settlement fixture has no wallet payment attempt.
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
VALUES (900106,'00000000-0000-4000-8000-000000000106',900102,900104,'completed','USD',400);
INSERT INTO finance.order_tenders(order_id,mode) VALUES (900106,'cash');
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
VALUES ('00000000-0000-4000-8000-000000000106',900104,'USD',1250,'order_total','platform','cash','truncate_minor',
 tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source,agreement_version_id)
VALUES (900106,1250,'preview_agreement','00000000-0000-4000-8000-000000000106');
INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor)
VALUES (900105,'platform',0,'clearing','USD',0);
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor,settled_commission_bps)
VALUES (9001061,'synthetic-cod-collect','cod_collect',900106,'USD',400,NULL),
       (9001062,'synthetic-cod-handover','cod_handover',900106,'USD',400,NULL),
       (9001063,'order_settle:900106','order_settle',900106,'USD',400,1250);
INSERT INTO finance.cod_custody(order_id,captain_person_id,store_id,currency,amount_minor,status,
 collect_request_id,collect_entry_id,handover_request_id,handover_entry_id,handed_over_by,handed_over_at)
VALUES (900106,900107,900104,'USD',400,'handed_over','00000000-0000-4000-8000-000000000306',9001061,
 '00000000-0000-4000-8000-000000000307',9001062,900101,clock_timestamp());
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
VALUES (9001063,900105,-400),(9001063,900102,350),(9001063,900104,50);
-- Mixed settlement preserves the wallet hold and separately collected cash.
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,
 handover_method,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name,delivery_source)
VALUES (900108,'00000000-0000-4000-8000-000000000108',900102,900109,'completed','USD',400,
 'delivery',900109,'City','Area','Address','Recipient','bthwani');
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
VALUES ('00000000-0000-4000-8000-000000000109',900109,'USD',1250,'order_total','platform','mixed','truncate_minor',
 tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source,agreement_version_id)
VALUES (900108,1250,'preview_agreement','00000000-0000-4000-8000-000000000109');
INSERT INTO finance.order_tenders(order_id,mode) VALUES (900108,'mixed');
INSERT INTO finance.order_tender_splits(order_id,wallet_minor,cash_minor,currency) VALUES (900108,250,150,'USD');
INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor)
VALUES (900107,'captain',900107,'earned','USD',0);
INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor)
VALUES (900108,'captain',900107,'escrow','USD',0);
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
VALUES (9001061,900105,-400),(9001061,900108,400),(9001062,900108,-400),(9001062,900105,400);
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor,settled_commission_bps)
VALUES (9001081,'order_hold:900108','order_hold',900108,'USD',250,NULL),
       (9001082,'synthetic-mixed-collect','cod_collect',900108,'USD',150,NULL),
       (9001083,'order_settle:900108','order_settle',900108,'USD',400,1250);
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
VALUES (9001081,900101,-250),(9001081,900103,250),(9001082,900105,150),(9001082,900107,-150),
       (9001083,900103,-250),(9001083,900105,-150),(9001083,900102,350),(9001083,900104,50);
INSERT INTO finance.cod_custody(order_id,captain_person_id,store_id,currency,amount_minor,status,collect_request_id,collect_entry_id)
VALUES (900108,900107,900109,'USD',150,'collected','00000000-0000-4000-8000-000000000308',9001082);
INSERT INTO finance.cod_reservations(order_id,assignment_revision,captain_person_id,account_id,currency,amount_minor,state)
VALUES (900108,1,900107,900107,'USD',150,'collected');
INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
VALUES ('00000000-0000-4000-8000-000000000308',900108,900102,1,400,'USD',9001081);
-- Replica mode bypasses the order insert trigger; retain the original beneficiary explicitly.
INSERT INTO finance.order_beneficiaries(order_id,merchant_id)
SELECT id,900103 FROM commerce.orders WHERE id BETWEEN 900101 AND 900108;
SET session_replication_role=origin;
