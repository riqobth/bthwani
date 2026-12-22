"""Exercise competing catalogue import steps in a disposable migrated database."""
from pathlib import Path


def verify(sql, writer, finish, wait, check, sleeping):
    fixture = Path(__file__).resolve().parents[2] / "backend/database/tests/catalogue_import_concurrency.sql"
    sql(fixture.read_text())
    store = sql("SELECT store_id FROM catalog.offer_import_jobs WHERE id='92542000-0000-4000-8000-000000000002'")
    call = ("SELECT catalog.offer_import_job('92542000-0000-4000-8000-000000000001',"
            + store + ",'advance','92542000-0000-4000-8000-000000000002',NULL,0);")
    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + call + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    second = writer("SET ROLE scope_runtime; " + call)
    wait(lambda: sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                     "AND wait_event_type='Lock' AND query LIKE '%offer_import_job%'") == "1")
    a, b = finish(first), finish(second)
    import json
    one, two = json.loads(a[1].splitlines()[0]), json.loads(b[1].splitlines()[0])
    check("Concurrent catalogue import steps return one committed result",
          a[0] == b[0] == 0 and one["next"] == two["next"] == 1 and
          sql("SELECT count(*) FROM catalog.store_items WHERE request_id='92542000-0000-4000-8000-000000000003'") == "1")
    check("Concurrent catalogue import preserves its durable cursor",
          sql("SELECT next_index FROM catalog.offer_import_jobs WHERE id='92542000-0000-4000-8000-000000000002'") == "1")
