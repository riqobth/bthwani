\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8971),(8972),(8973);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89710000-0000-4000-8000-000000000001',8971),
 ('89720000-0000-4000-8000-000000000001',8972),
 ('89730000-0000-4000-8000-000000000001',8973);
INSERT INTO operators.operators(id,person_id,state) VALUES (8971,8971,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='89710000-0000-4000-8000-000000000001';
 owner_id uuid:='89720000-0000-4000-8000-000000000001';
 other_id uuid:='89730000-0000-4000-8000-000000000001';
 city bigint;
 area bigint;
 addr bigint;
BEGIN
 city:=geography.create_city(op,'YE','عدن');
 area:=geography.create_service_area(op,city,'كريتر');
 ASSERT geography.create_customer_address_with_pin(owner_id,'منزل',area,'شارع 1','علي',true,91,44)=-2;
 ASSERT geography.create_customer_address_with_pin(owner_id,'منزل',area,'شارع 1','علي',true,15,NULL)=-2;
 addr:=geography.create_customer_address_with_pin(owner_id,'منزل',area,'شارع 1','علي',true,15.1234567,44);
 ASSERT addr>0;
 ASSERT (SELECT latitude=15.1234567 AND longitude=44 AND revision=1 FROM geography.customer_saved_addresses WHERE provider_subject=owner_id AND id=addr);
 ASSERT geography.update_customer_address_with_pin(other_id,addr,1,'منزل',area,'شارع 1','علي',true,true,16,45)=0;
 ASSERT geography.update_customer_address_with_pin(owner_id,addr,9,'منزل',area,'شارع 1','علي',true,true,16,45)=-1;
 ASSERT geography.update_customer_address_with_pin(owner_id,addr,1,'منزل',area,'شارع 1','علي',true,false,NULL,NULL)=2;
 ASSERT (SELECT latitude=15.1234567 FROM geography.customer_saved_addresses WHERE provider_subject=owner_id AND id=addr);
 ASSERT geography.update_customer_address_with_pin(owner_id,addr,2,'منزل',area,'شارع 2','علي',true,false,NULL,NULL)=3;
 ASSERT (SELECT latitude IS NULL AND longitude IS NULL FROM geography.customer_saved_addresses WHERE provider_subject=owner_id AND id=addr);
 ASSERT geography.update_customer_address_with_pin(owner_id,addr,3,'منزل',area,'شارع 2','علي',true,true,16,45)=4;
 ASSERT geography.update_customer_address_with_pin(owner_id,addr,4,'منزل',area,'شارع 2','علي',true,true,NULL,NULL)=5;
 ASSERT (SELECT latitude IS NULL AND longitude IS NULL FROM geography.customer_saved_addresses WHERE provider_subject=owner_id AND id=addr);
END $$;
ROLLBACK;
