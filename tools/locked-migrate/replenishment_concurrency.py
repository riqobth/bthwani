"""Verify purchase unit-period capture against concurrent stock relabels."""


def verify(sql, writer, finish, wait, sleeping, check):
    sql("""BEGIN;
      INSERT INTO identity.people(id) VALUES (92691),(92692);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
       ('92691000-0000-4000-8000-000000000001',92691),('92692000-0000-4000-8000-000000000002',92692);
      INSERT INTO operators.operators(id,person_id,state) VALUES (92691,92691,'active');
      INSERT INTO merchants.merchants(id,person_id,state) VALUES (92692,92692,'active');
      DO $$ DECLARE op uuid:='92691000-0000-4000-8000-000000000001';
       m uuid:='92692000-0000-4000-8000-000000000002'; city bigint; area bigint; s bigint; item bigint;
      BEGIN
       city:=geography.create_city(op,'YE','مدينة اختبار التزامن');
       area:=geography.create_service_area(op,city,'منطقة اختبار التزامن');
       s:=merchants.create_draft(m,gen_random_uuid(),'متجر اختبار التزامن');
       PERFORM merchants.save_draft(m,s,1,'متجر اختبار التزامن','عدن','شارع','بقالة','submitted');
       PERFORM merchants.review_submission(op,s,2,'publish','');
       item:=catalog.create_item(m,s,gen_random_uuid(),'صنف التزامن','قطعة',100,'YER',5,true);
       PERFORM inventory.create_purchase_order(m,s,item,gen_random_uuid(),'مورد سابق',3);
      END $$;
      COMMIT;""")
    store, item = sql("""SELECT i.store_id||','||i.id FROM catalog.store_items i
      JOIN catalog.products p ON p.id=(SELECT v.product_id FROM catalog.variants v
       JOIN catalog.store_skus k ON k.variant_id=v.id WHERE k.id=i.sku_id)
      WHERE p.title='صنف التزامن'""").split(",")
    merchant="'92692000-0000-4000-8000-000000000002'"
    def relabel(unit):
        return (f"SELECT catalog.update_item({merchant},{store},{item},"
                f"(SELECT revision FROM catalog.store_items WHERE id={item}),"
                f"'صنف التزامن','{unit}',100,'YER',5,true)")
    def purchase():
        return f"SELECT inventory.create_purchase_order({merchant},{store},{item},gen_random_uuid(),'مورد جديد',4)"
    def blocked(marker):
        return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                   f"AND wait_event_type='Lock' AND query LIKE '%{marker}%'") == "1"

    changing=writer("BEGIN; "+relabel("كيس")+"; SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping()=="1")
    buying=writer("/* replenishment-purchase */ "+purchase())
    wait(lambda: blocked("replenishment-purchase"))
    a,b=finish(changing),finish(buying)
    check("Purchase waits for concurrent unit change",a[0]==b[0]==0)
    evidence=sql(f"SELECT inventory.replenishment_evidence({merchant},{store},{item})")
    import json
    e=json.loads(evidence)
    check("Purchase captures the committed unit epoch",e["unit"]=="كيس" and e["incoming"]=="4"
          and e["unverifiedOrders"]=="1")

    buying=writer("BEGIN; "+purchase()+"; SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping()=="1")
    changing=writer("/* replenishment-relabel */ "+relabel("قطعة"))
    wait(lambda: blocked("replenishment-relabel"))
    a,b=finish(buying),finish(changing)
    check("Unit change waits for concurrent purchase",a[0]==b[0]==0)
    e=json.loads(sql(f"SELECT inventory.replenishment_evidence({merchant},{store},{item})"))
    check("Reverting a unit does not reuse prior purchase epochs",
          e["unit"]=="قطعة" and e["incoming"]=="0" and e["unverifiedOrders"]=="3")
    supplier=json.loads(sql(f"SELECT inventory.create_supplier({merchant},{store},gen_random_uuid(),'مورد المراجعة')"))["id"]
    request=sql("SELECT gen_random_uuid()")
    changing=writer("BEGIN; "+relabel("كيس")+"; SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping()=="1")
    guarded=writer(f"/* replenishment-guard */ SELECT inventory.create_reviewed_purchase({merchant},{store},{item},"
                   f"'{request}','{supplier}','مورد المراجعة',2,'{e['stockId']}',{e['unitEpoch']})")
    wait(lambda: blocked("replenishment-guard"))
    a,b=finish(changing),finish(guarded)
    check("Reviewed purchase rejects a concurrently changed unit",a[0]==b[0]==0 and b[1].strip()=="409")
    check("Rejected reviewed purchase leaves no order",
          sql(f"SELECT count(*) FROM inventory.purchase_orders WHERE request_id='{request}'")=="0")
