-- Disposable verification database only.
BEGIN;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (918001),(918002),(918003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000918001',918001),
 ('00000000-0000-4000-8000-000000918002',918002),
 ('00000000-0000-4000-8000-000000918003',918003);
INSERT INTO fulfillment.captains(person_id,active,availability_revision,service) VALUES (918002,true,1,'passenger');
-- Construct terminal historical journeys without replaying unrelated checkout and custody workflows.
SET LOCAL session_replication_role=replica;
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method,
 delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name,delivery_source)
 OVERRIDING SYSTEM VALUE VALUES (918010,'00000000-0000-4000-8000-000000918010',918001,902002,'completed','YER',1000,
 'delivery',916011,'City','Area','Address','Recipient','bthwani');
INSERT INTO fulfillment.deliveries(order_id,stage,captain_id,assignment_fenced)
 VALUES(918010,'delivered',918002,true);
INSERT INTO mobility.rides(id,customer_person_id,captain_person_id,pickup_area_id,pickup_address,dropoff_area_id,
 dropoff_address,vehicle_class,status,fare_minor,fare_currency,request_id)
 OVERRIDING SYSTEM VALUE VALUES(918011,918001,918002,916011,'A',916011,'B','economy','completed',1000,'YER',
 '00000000-0000-4000-8000-000000918011');
SET LOCAL session_replication_role=origin;
DO $$ DECLARE src bigint; clearing bigint; entry bigint; BEGIN
 src:=finance.ensure_account('customer',918001,'available','YER');
 clearing:=finance.ensure_account('platform',0,'clearing','YER');
 entry:=finance.next_entry('tip_fixture_fund','topup',918001,'YER',1000);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-1000),(entry,src,1000);
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=src;
END $$;
COMMIT;
