"""Exercise shipment and catalogue serialization on disposable PostgreSQL."""


def verify(sql, writer, finish, wait, sleeping, check):
    sql("""BEGIN;
      INSERT INTO identity.people(id) VALUES (92791),(92792);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
       ('92791000-0000-4000-8000-000000000001',92791),('92792000-0000-4000-8000-000000000002',92792);
      INSERT INTO operators.operators(id,person_id,state) VALUES (92791,92791,'active');
      INSERT INTO merchants.merchants(id,person_id,state) VALUES (92792,92792,'active');
      DO $$ DECLARE op uuid:='92791000-0000-4000-8000-000000000001';
       m uuid:='92792000-0000-4000-8000-000000000002'; c bigint; a bigint; s bigint;
      BEGIN
       c:=geography.create_city(op,'YE','مدينة اختبار الشحنة');
       a:=geography.create_service_area(op,c,'منطقة اختبار الشحنة');
       s:=merchants.create_draft(m,gen_random_uuid(),'متجر اختبار الشحنة');
       PERFORM merchants.save_draft(m,s,1,'متجر اختبار الشحنة','عدن','شارع','بقالة','submitted');
       PERFORM merchants.review_submission(op,s,2,'publish','');
       PERFORM catalog.create_item(m,s,gen_random_uuid(),'صنف اختبار الشحنة','قطعة',100,'YER',10,true);
       PERFORM merchants.save_store_branch(m,s,'92793000-0000-4000-8000-000000000003',0,'فرع','شارع',a,true);
      END $$;
      COMMIT;""")
    store, item, stock = sql("""SELECT store_id||','||id||','||stock_id FROM catalog.store_items
      WHERE store_id=(SELECT o.store_id FROM merchants.store_owners o JOIN merchants.merchants m
        ON m.id=o.merchant_id WHERE m.person_id=92792)""").split(",")
    merchant = "'92792000-0000-4000-8000-000000000002'"
    branch = "'92793000-0000-4000-8000-000000000003'"

    def dispatch(reference):
        return (f"SELECT inventory.record_stock_shipment({merchant},{store},{item},gen_random_uuid(),"
                f"NULL,'{stock}',{branch},'dispatch',1,'{reference}')")

    def relabel():
        return (f"SELECT catalog.update_item({merchant},{store},{item},"
                f"(SELECT revision FROM catalog.store_items WHERE id={item}),'صنف اختبار الشحنة',"
                "'كيس',100,'YER',9,true)")

    def blocked(marker):
        return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                   f"AND wait_event_type='Lock' AND query LIKE '%{marker}%'") == "1"

    shipping = writer("BEGIN; " + dispatch("concurrent") + "; SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    changing = writer("/* shipment-unit-change */ " + relabel())
    wait(lambda: blocked("shipment-unit-change"))
    a, b = finish(shipping), finish(changing)
    check("Relabel waits for dispatch and returns conflict", a[0] == b[0] == 0 and b[1].strip() == "-1")
    check("Rejected relabel preserves original unit", sql(f"SELECT unit FROM inventory.stock WHERE id='{stock}'") == "قطعة")
    shipment = sql(f"SELECT id FROM inventory.stock_shipments WHERE stock_id='{stock}'")
    sql(f"SELECT inventory.record_stock_shipment({merchant},{store},{item},gen_random_uuid(),"
        f"'{shipment}',NULL,NULL,'loss',1,'resolved')")
    check("Resolved shipment permits relabel", int(sql(relabel())) > 0)

    changing = writer("BEGIN; " + relabel().replace("'كيس'", "'قطعة'") + "; SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    shipping = writer("/* shipment-after-relabel */ " + dispatch("after-relabel"))
    wait(lambda: blocked("shipment-after-relabel"))
    a, b = finish(changing), finish(shipping)
    check("Dispatch waits for relabel and uses the committed unit", a[0] == b[0] == 0 and
          sql(f"SELECT unit FROM inventory.stock_shipments WHERE stock_id='{stock}' AND reference='after-relabel'") == "قطعة")
