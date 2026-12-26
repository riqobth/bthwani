"""Exercise measured checkout and replay in separate disposable PostgreSQL sessions."""


def verify(sql, writer, finish, wait, sleeping, check):
    op = "'19998601-0000-4000-8000-000000000001'"
    merchant = "'19998602-0000-4000-8000-000000000001'"
    customer = "'19998603-0000-4000-8000-000000000001'"
    other = "'19998604-0000-4000-8000-000000000001'"
    sql(f"""BEGIN;
      INSERT INTO identity.people(id) VALUES (19998601),(19998602),(19998603),(19998604);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
       ({op},19998601),({merchant},19998602),({customer},19998603),({other},19998604);
      INSERT INTO operators.operators(id,person_id,state) VALUES(19998601,19998601,'active');
      INSERT INTO merchants.merchants(id,person_id,state) VALUES(19998602,19998602,'active');
      DO $$ DECLARE c bigint; a bigint; s bigint; v bigint; j jsonb;
      BEGIN
        c:=geography.create_city({op},'YE','Measured checkout race city');
        a:=geography.create_service_area({op},c,'Measured checkout race area');
        s:=merchants.create_draft({merchant},gen_random_uuid(),'Measured checkout race');
        PERFORM merchants.save_categorized_draft({merchant},s,1,'Measured checkout race','City','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='المطاعم'),'submitted');
        PERFORM merchants.review_submission({op},s,2,'publish','');
        PERFORM merchants.set_store_availability({merchant},s,1,true,'',true,true,next_service_area_ids=>ARRAY[a]);
        j:=catalog.save_shared_product({op},0,0,'Measured checkout race','Brand','Bulk','{{}}','');
        PERFORM catalog.assign_product_category({op},(j->>'productId')::bigint,1,
         (catalog.manage_product_category({op},'create',0,gen_random_uuid(),NULL,
          jsonb_build_object('nameAr','اختبار التصنيف '||gen_random_uuid()::text,'nameEn','','aliases','[]'::jsonb,
           'active',true,'parentId',NULL,'sortOrder',0,'icon','grid'))->>'id')::bigint);
        v:=(j->>'variantId')::bigint;
        PERFORM catalog.create_variable_sale_offer({merchant},s,v,gen_random_uuid(),'mass',1000,'YER',1000,true);
      END $$;
      COMMIT;""")
    store = sql("SELECT o.store_id FROM merchants.store_owners o JOIN merchants.merchants m "
                "ON m.id=o.merchant_id WHERE m.person_id=19998602")
    item = sql(f"SELECT id FROM catalog.store_items WHERE store_id={store}")
    revision = sql(f"SELECT revision FROM catalog.variable_offer_terms WHERE item_id={item}")
    if not all(x.isdigit() for x in (store, item, revision)):
        raise AssertionError("Measured race offer is missing")
    key = "'19998600-0000-4000-8000-000000000011'"

    def order(actor, request, amount=700):
        return (f"SELECT commerce.create_measured_pickup_order({actor},{store},{request},{item},"
                f"'mass',{amount},{revision},1000,'YER',NULL,NULL,"
                "jsonb_build_object('name','Measured checkout race','city','City','address','Street'));")

    def blocked(marker):
        return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                   f"AND wait_event_type='Lock' AND query LIKE '%{marker}%'") == "1"

    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + order(customer, key) + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    competing = writer("/* measured-race-competitor */ SET ROLE scope_runtime; "
                       + order(other, "'19998600-0000-4000-8000-000000000012'", 200))
    replay = writer("/* measured-race-replay */ SET ROLE scope_runtime; " + order(customer, key))
    wait(lambda: blocked("measured-race-competitor"))
    wait(lambda: blocked("measured-race-replay"))
    a, b, c = finish(first), finish(competing), finish(replay)
    first_id = next((line.strip() for line in a[1].splitlines() if line.strip().isdigit()), "")
    second_id = next((line.strip() for line in b[1].splitlines() if line.strip().isdigit()), "")
    check("Concurrent customers retain the same reviewed terms when stock suffices",
          a[0] == b[0] == c[0] == 0 and first_id and int(first_id) > 0
          and second_id and int(second_id) > 0 and second_id != first_id and c[1].strip() == first_id
          and sql(f"SELECT count(*),sum(r.quantity),min(s.available_qty) FROM commerce.orders o "
                  f"JOIN inventory.reservations r ON r.order_id=o.id JOIN inventory.stock s ON s.id=r.stock_id "
                  f"WHERE o.store_id={store}") == "2|900|100")
    denied = writer("SET ROLE scope_runtime; " + order(other, "'19998600-0000-4000-8000-000000000013'"))
    denied_result = finish(denied)
    check("Concurrent checkout still rejects insufficient live stock",
          denied_result[0] == 0 and denied_result[1].strip() == "-3")
    sql(f"UPDATE catalog.store_items SET price_minor=1100 WHERE id={item}")
    stale = finish(writer("SET ROLE scope_runtime; " + order(other, "'19998600-0000-4000-8000-000000000014'", 50)))
    check("Changed commercial terms reject stale measured consent",
          stale[0] == 0 and stale[1].strip() == "-1")
