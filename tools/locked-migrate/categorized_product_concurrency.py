"""Check concurrent Operator creation replay through the runtime role."""


def verify(sql, writer, finish, wait, sleeping, check, operator):
    category = sql("SELECT id FROM catalog.product_categories WHERE active ORDER BY id LIMIT 1")
    key = sql("SELECT gen_random_uuid()")
    call = (f"SELECT catalog.create_categorized_shared_product('{operator}','{key}',{category},"
            "'منتج إنشاء متزامن فريد','','عبوة','{}','');")
    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + call + " SELECT pg_sleep(2); COMMIT;")
    wait(lambda: sleeping() == "1")
    second = writer("SET ROLE scope_runtime; " + call)
    wait(lambda: sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                     "AND wait_event_type='Lock' AND query LIKE '%create_categorized_shared_product%'") == "1")
    a, b = finish(first), finish(second)
    import json
    one = json.loads(a[1].strip())
    two = json.loads(b[1].strip())
    check("Concurrent categorized product creation replays one receipt",
          a[0] == b[0] == 0 and one == two and str(one["categoryId"]) == category)
