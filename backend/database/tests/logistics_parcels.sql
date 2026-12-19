\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (89941),(89942);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89941000-0000-4000-8000-000000000001',89941),
 ('89942000-0000-4000-8000-000000000001',89942);
DO $$
DECLARE
 c1 uuid:='89941000-0000-4000-8000-000000000001';
 c2 uuid:='89942000-0000-4000-8000-000000000001';
 p jsonb;
 pid bigint;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 p:=logistics.create_parcel_request(c1,1,'كريتر - شارع أروى',2,'المنصورة - شارع التسعين','أحمد صالح','مستندات مغلفة');
 pid:=(p->>'id')::bigint;
 ASSERT p->>'status'='requested' AND (p->>'revision')::bigint=1 AND p->>'quoteMinor' IS NULL;

 -- Isolation: c2 cannot see or cancel c1 parcel
 ASSERT jsonb_array_length(logistics.list_customer_parcels(c2))=0;
 ASSERT logistics.cancel_customer_parcel(c2,pid,1) IS NULL;

 -- Quote requires amount and currency
 BEGIN
  PERFORM logistics.operator_update_parcel(pid,1,'quoted',NULL,NULL,'');
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;

 p:=logistics.operator_update_parcel(pid,1,'quoted',1500,'YER','السعر شامل الاستلام');
 ASSERT p->>'status'='quoted' AND (p->>'quoteMinor')::bigint=1500 AND p->>'quoteCurrency'='YER' AND (p->>'revision')::bigint=2;

 -- Stale revision rejected
 BEGIN
  PERFORM logistics.cancel_customer_parcel(c1,pid,1);
  ASSERT false;
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;

 p:=logistics.operator_update_parcel(pid,2,'in_transit',NULL,NULL,'في الطريق');
 ASSERT p->>'status'='in_transit' AND (p->>'revision')::bigint=3;

 -- Cannot cancel once in_transit
 BEGIN
  PERFORM logistics.cancel_customer_parcel(c1,pid,3);
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;

 ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(logistics.operator_list_parcels()) r WHERE (r->>'id')::bigint=pid);
END;
$$;
ROLLBACK;
