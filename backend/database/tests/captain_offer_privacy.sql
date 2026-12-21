\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96201),(96202),(96203);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96201000-0000-4000-8000-000000000001',96201),
 ('96202000-0000-4000-8000-000000000001',96202),
 ('96203000-0000-4000-8000-000000000001',96203);
INSERT INTO fulfillment.captains(person_id,active,available_until)
 VALUES (96202,true,now()+interval '1 hour'),(96203,true,now()+interval '1 hour');
DO $$
DECLARE
 customer uuid:='96201000-0000-4000-8000-000000000001';
 captain uuid:='96202000-0000-4000-8000-000000000001';
 other uuid:='96203000-0000-4000-8000-000000000001';
 r jsonb; p jsonb; offer jsonb; rid bigint; pid bigint;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 r:=mobility.request_ride(customer,1,'عنوان خاص',2,'وجهة خاصة','economy');
 rid:=(r->>'id')::bigint;
 p:=logistics.create_parcel_request(customer,1,'عنوان خاص',2,'وجهة خاصة','مستلم خاص','وصف خاص',gen_random_uuid());
 pid:=(p->>'id')::bigint;
 p:=logistics.operator_update_parcel(pid,1,'quoted',100,'YER','ملاحظة خاصة');
 SELECT v INTO offer FROM jsonb_array_elements(mobility.captain_list_rides(captain)) v WHERE (v->>'id')::bigint=rid;
 ASSERT offer IS NOT NULL AND offer->>'status'='requested' AND offer ? 'pickupAreaId';
 ASSERT NOT (offer ?| ARRAY['customerPersonId','pickupAddress','dropoffAddress','captainPersonId']);
 SELECT v INTO offer FROM jsonb_array_elements(logistics.captain_list_parcels(captain)) v WHERE (v->>'id')::bigint=pid;
 ASSERT offer IS NOT NULL AND offer->>'status'='quoted' AND (offer->>'quoteMinor')::bigint=100;
 ASSERT NOT (offer ?| ARRAY['customerPersonId','pickupAddress','dropoffAddress','recipientName','parcelDescription','operatorNote','captainPersonId']);
 r:=mobility.captain_transition_ride(captain,rid,1,'accept');
 p:=logistics.captain_transition_parcel(captain,pid,2,'accept');
 ASSERT r->>'pickupAddress'='عنوان خاص' AND p->>'recipientName'='مستلم خاص';
 ASSERT EXISTS (SELECT FROM jsonb_array_elements(mobility.captain_list_rides(captain)) v WHERE (v->>'id')::bigint=rid AND v->>'pickupAddress'='عنوان خاص');
 ASSERT EXISTS (SELECT FROM jsonb_array_elements(logistics.captain_list_parcels(captain)) v WHERE (v->>'id')::bigint=pid AND v->>'operatorNote'='ملاحظة خاصة');
 ASSERT NOT EXISTS (SELECT FROM jsonb_array_elements(mobility.captain_list_rides(other)) v WHERE (v->>'id')::bigint=rid);
 ASSERT NOT EXISTS (SELECT FROM jsonb_array_elements(logistics.captain_list_parcels(other)) v WHERE (v->>'id')::bigint=pid);
 ASSERT mobility.captain_list_rides(customer) IS NULL AND logistics.captain_list_parcels(customer) IS NULL;
END;
$$;
ROLLBACK;
