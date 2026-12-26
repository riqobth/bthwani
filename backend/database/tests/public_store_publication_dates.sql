BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (93101),(93102);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('93101000-0000-4000-8000-000000000001',93101),
 ('93102000-0000-4000-8000-000000000001',93102);
INSERT INTO operators.operators(id,person_id,state) VALUES (93101,93101,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (93102,93102,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='93101000-0000-4000-8000-000000000001';
 owner uuid:='93102000-0000-4000-8000-000000000001';
 category bigint; store bigint;
BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','merchants.store_drafts','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege('scope_runtime','merchants.public_store_publication_dates','INSERT,UPDATE,DELETE');
 SELECT (c->>'id')::bigint INTO category FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) c
  WHERE c->>'destination'='stores' LIMIT 1;
 ASSERT category>0;
 store:=merchants.create_draft(owner,gen_random_uuid(),'متجر تاريخ النشر');
 PERFORM set_config('bthwani.test_store',store::text,true);
 ASSERT store>0 AND NOT EXISTS(SELECT FROM merchants.public_store_publication_dates WHERE id=store);
 ASSERT merchants.save_categorized_draft(owner,store,1,'متجر تاريخ النشر','عدن','شارع 1',category,'submitted')=2;
 ASSERT NOT EXISTS(SELECT FROM merchants.public_store_publication_dates WHERE id=store);
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT (SELECT published_at=transaction_timestamp() FROM merchants.public_store_publication_dates WHERE id=store);
 ASSERT EXISTS(SELECT FROM merchants.direct_stores WHERE id=store);
END;
$$;
RESET ROLE;
UPDATE merchants.merchants SET state='suspended' WHERE id=93102;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 ASSERT NOT EXISTS(SELECT FROM merchants.public_store_publication_dates WHERE id=current_setting('bthwani.test_store')::bigint);
END;
$$;
RESET ROLE;
ROLLBACK;
