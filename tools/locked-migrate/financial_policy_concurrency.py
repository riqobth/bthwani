"""Verify Store-scoped financial policy commands against concurrent PostgreSQL sessions."""
import json


def verify(sql, writer, finish, wait, sleeping, check):
    sql("""BEGIN;
      INSERT INTO identity.people(id) VALUES (99621),(99622);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
        ('99621000-0000-4000-8000-000000000001',99621),('99622000-0000-4000-8000-000000000001',99622);
      INSERT INTO operators.operators(id,person_id,state) VALUES (99621,99621,'active'),(99622,99622,'active');
      INSERT INTO merchants.stores(id,name) VALUES (99621,'Concurrent policy fixture');
      INSERT INTO finance.store_commission_publishers(person_id,store_id) VALUES (99621,99621),(99622,99621);
      COMMIT;""")
    actor_a = "'99621000-0000-4000-8000-000000000001'"
    actor_b = "'99622000-0000-4000-8000-000000000001'"
    key = "'99621000-0000-4000-8000-000000000011'"
    second_key = "'99622000-0000-4000-8000-000000000012'"
    third_key = "'99621000-0000-4000-8000-000000000013'"

    def publish(actor, bps, revision, request):
        return f"SELECT finance.set_store_commission_policy({actor},99621,{bps},{revision},{request});"

    def blocked(marker):
        return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                   f"AND wait_event_type='Lock' AND query LIKE '%{marker}%'") == "1"

    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + publish(actor_a, 500, 0, key)
                   + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    retry = writer("/* policy-identical-retry */ SET ROLE scope_runtime; " + publish(actor_a, 500, 0, key))
    wait(lambda: blocked("policy-identical-retry"))
    a, b = finish(first), finish(retry)
    first_receipt, retry_receipt = json.loads(a[1].splitlines()[0]), json.loads(b[1].strip())
    check("Concurrent identical financial policy requests return the original receipt",
          a[0] == b[0] == 0 and first_receipt == retry_receipt and first_receipt["revision"] == 1
          and sql("SELECT count(*) FROM finance.store_commission_policy_receipts WHERE store_id=99621") == "1")

    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + publish(actor_a, 600, 1, third_key)
                   + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    competing = writer("/* policy-competing-publisher */ SET ROLE scope_runtime; " + publish(actor_b, 700, 1, second_key))
    wait(lambda: blocked("policy-competing-publisher"))
    a, b = finish(first), finish(competing)
    check("Concurrent financial policy publishers cannot overwrite the same revision",
          a[0] == b[0] == 0 and b[1].strip() == "409"
          and sql("SELECT commission_bps||':'||revision FROM finance.store_commissions WHERE store_id=99621") == "600:2")

    active = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + publish(actor_a, 800, 2, "'99621000-0000-4000-8000-000000000014'")
                    + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    revoke = writer("/* policy-revoke-grant */ UPDATE finance.store_commission_publishers "
                    "SET enabled=false WHERE person_id=99621 AND store_id=99621;")
    wait(lambda: blocked("policy-revoke-grant"))
    a, b = finish(active), finish(revoke)
    replay = sql("SET ROLE scope_runtime; " + publish(actor_a, 500, 0, key)).splitlines()[-1]
    check("Revocation serializes with publication and denies subsequent replay",
          a[0] == b[0] == 0 and replay == "403"
          and sql("SELECT commission_bps||':'||revision FROM finance.store_commissions WHERE store_id=99621") == "800:3")

    # A checkout concurrent with an uncommitted publication must capture the
    # previous committed rate. Later orders must capture the new rate, without
    # changing the earlier order's immutable terms.
    sql("""BEGIN;
      SET LOCAL plpgsql.check_asserts=on;
      INSERT INTO identity.people(id) VALUES (99623),(99624);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
        ('99623000-0000-4000-8000-000000000001',99623),('99624000-0000-4000-8000-000000000001',99624);
      INSERT INTO merchants.merchants(id,person_id,state) VALUES (99623,99623,'active');
      DO $$ DECLARE target bigint; item bigint; receipt jsonb;
      BEGIN
        target:=merchants.create_draft('99623000-0000-4000-8000-000000000001',
          '99623000-0000-4000-8000-000000000002','Concurrent order policy');
        ASSERT target>0;
        ASSERT merchants.save_categorized_draft('99623000-0000-4000-8000-000000000001',target,1,
          'Concurrent order policy','Aden','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
        ASSERT merchants.review_submission('99622000-0000-4000-8000-000000000001',target,2,'publish','')=3;
        item:=catalog.create_item('99623000-0000-4000-8000-000000000001',target,
          '99623000-0000-4000-8000-000000000003','Policy item','unit',500,'YER',10,true);
        ASSERT item>0;
        INSERT INTO finance.store_commission_publishers(person_id,store_id) VALUES (99622,target);
        receipt:=finance.set_store_commission_policy('99622000-0000-4000-8000-000000000001',target,500,0,
          '99622000-0000-4000-8000-000000000021');
        ASSERT receipt->>'revision'='1';
      END $$;
      COMMIT;""")
    target = sql("SELECT store_id FROM merchants.store_drafts WHERE request_id='99623000-0000-4000-8000-000000000002'")
    item = sql("SELECT id FROM catalog.store_items WHERE request_id='99623000-0000-4000-8000-000000000003'")
    active = writer("BEGIN; SET LOCAL ROLE scope_runtime; SELECT finance.set_store_commission_policy("
                    f"{actor_b},{target},700,1,'99622000-0000-4000-8000-000000000022'); SELECT pg_sleep(6); COMMIT;")
    wait(lambda: sleeping() == "1")

    def checkout(key):
        return ("SET ROLE scope_runtime; SELECT commerce.create_order_with_saved_address('99624000-0000-4000-8000-000000000001',"
                f"{target},'{key}',ARRAY[{item}]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,"
                "NULL,NULL,NULL,NULL,'wallet',false,NULL,NULL,NULL);")

    first_order = finish(writer(checkout('99624000-0000-4000-8000-000000000011')))
    still_uncommitted = sleeping() == "1"
    publication = finish(active)
    second_order = finish(writer(checkout('99624000-0000-4000-8000-000000000012')))
    terms = sql("SELECT t.commission_bps||':'||t.source FROM finance.order_commission_terms t "
                "JOIN commerce.orders o ON o.id=t.order_id WHERE o.request_id IN "
                "('99624000-0000-4000-8000-000000000011','99624000-0000-4000-8000-000000000012') ORDER BY o.request_id")
    check("Concurrent checkout captures only committed policy and preserves historical terms",
          first_order[0] == publication[0] == second_order[0] == 0
          and first_order[1].strip().isdigit() and int(first_order[1].strip()) > 0
          and second_order[1].strip().isdigit() and int(second_order[1].strip()) > 0
          and still_uncommitted and terms == "500:preview_configured\n700:preview_configured")
