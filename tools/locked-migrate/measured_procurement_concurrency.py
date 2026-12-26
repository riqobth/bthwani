"""Exercise measured procurement serialization against real PostgreSQL sessions."""
import json


def verify(sql, writer, finish, wait, sleeping, check):
    merchant = "'93292000-0000-4000-8000-000000000002'"
    sql(f"""BEGIN;
      INSERT INTO identity.people(id) VALUES (932991),(932992);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
       ('93291000-0000-4000-8000-000000000001',932991),({merchant},932992);
      INSERT INTO operators.operators(id,person_id,state) VALUES(932991,932991,'active');
      INSERT INTO merchants.merchants(id,person_id,state) VALUES(932992,932992,'active');
      DO $$ DECLARE op uuid:='93291000-0000-4000-8000-000000000001';
       c bigint; a bigint; s bigint; p jsonb;
      BEGIN
       c:=geography.create_city(op,'YE','Procurement concurrency city');
       a:=geography.create_service_area(op,c,'Procurement concurrency area');
       s:=merchants.create_draft({merchant},gen_random_uuid(),'Procurement concurrency store');
       PERFORM merchants.save_categorized_draft({merchant},s,1,'Procurement concurrency store','Aden','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted');
       PERFORM merchants.review_submission(op,s,2,'publish','');
       p:=catalog.save_shared_product(op,0,0,'Procurement concurrency product','','Bulk','{{}}','');
       PERFORM catalog.assign_product_category(op,(p->>'productId')::bigint,1,
        (catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,
         jsonb_build_object('nameAr','اختبار التصنيف '||gen_random_uuid()::text,'nameEn','','aliases','[]'::jsonb,
          'active',true,'parentId',NULL,'sortOrder',0,'icon','grid'))->>'id')::bigint);
       PERFORM catalog.create_variable_sale_offer({merchant},s,(p->>'variantId')::bigint,gen_random_uuid(),'mass',100,'YER',2000,true);
       PERFORM inventory.create_supplier({merchant},s,gen_random_uuid(),'Procurement concurrency supplier');
      END $$;
      COMMIT;""")
    store, item = sql("""SELECT i.store_id||','||i.id FROM catalog.store_items i
      JOIN merchants.stores s ON s.id=i.store_id WHERE s.name='Procurement concurrency store'""").split(",")
    evidence = json.loads(sql(f"SELECT inventory.replenishment_evidence({merchant},{store},{item})"))
    stock, epoch = evidence["stockId"], evidence["unitEpoch"]
    supplier = sql(f"SELECT id FROM inventory.suppliers WHERE store_id={store}")
    request = "'93292000-0000-4000-8000-000000000010'"
    receipt = "'93292000-0000-4000-8000-000000000011'"

    def create(quantity):
        return (f"SELECT inventory.create_measured_purchase({merchant},{store},{item},'mass',"
                f"{request},'{supplier}','Procurement concurrency supplier',{quantity},'{stock}',{epoch});")

    held = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + create(1000) + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    replay = writer("SET ROLE scope_runtime; " + create(1000))
    conflict = writer("SET ROLE scope_runtime; " + create(999))
    a, b, c = finish(held), finish(replay), finish(conflict)
    order = sql(f"SELECT id FROM inventory.purchase_orders WHERE request_id={request}")
    check("Concurrent measured purchase creates one order and rejects changed replay",
          a[0] == b[0] == c[0] == 0 and c[1].strip() == "409" and
          sql(f"SELECT count(*) FROM inventory.purchase_orders WHERE request_id={request}") == "1")

    def receive(key, quantity, reference):
        return (f"SELECT inventory.receive_measured_purchase({merchant},{store},{item},'mass',"
                f"'{order}',{key},'{stock}',NULL,{quantity},'{reference}',NULL,NULL);")

    held = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + receive(receipt, 600, "first") +
                  " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    excess = writer("SET ROLE scope_runtime; " + receive("gen_random_uuid()", 500, "excess"))
    cancel = writer("SET ROLE scope_runtime; " +
                    f"SELECT inventory.cancel_measured_purchase({merchant},{store},{item},'mass',"
                    f"'{order}',gen_random_uuid(),'{stock}',1000);")
    a, b, c = finish(held), finish(excess), finish(cancel)
    check("Concurrent receipt prevents overreceipt and stale cancellation",
          a[0] == b[0] == c[0] == 0 and b[1].strip() == c[1].strip() == "409" and
          sql(f"SELECT count(*) FROM inventory.purchase_order_receipts WHERE order_id='{order}'") == "1" and
          sql(f"SELECT quantity FROM inventory.stock_receipts WHERE request_id={receipt}") == "600")

    held = writer("BEGIN; SET LOCAL ROLE scope_runtime; " +
                  receive("'93292000-0000-4000-8000-000000000012'", 100, "second") +
                  " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    revoke = writer(f"UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE store_id={store};")
    wait(lambda: sql("SELECT count(*) FROM pg_stat_activity WHERE pid<>pg_backend_pid() "
                     "AND wait_event_type='Lock' AND query LIKE '%UPDATE identity.store_access_grants%'") == "1")
    a, b = finish(held), finish(revoke)
    denied = finish(writer("SET ROLE scope_runtime; " + create(1000)))
    check("Grant revocation serializes with a receipt and prevents subsequent replay",
          a[0] == b[0] == denied[0] == 0 and denied[1].strip() == "404")
