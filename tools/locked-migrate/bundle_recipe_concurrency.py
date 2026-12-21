"""Exercise concurrent recipe replay in the verifier's disposable PostgreSQL."""
import json
import subprocess
import time


def verify(container):
    base = ["docker", "exec", container, "psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "stores", "-c"]

    def query(statement):
        return subprocess.run([*base, statement], text=True, capture_output=True, check=True, timeout=20).stdout.strip()

    def wait_for(statement):
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            if query(statement) == "t":
                return
            time.sleep(.1)
        raise RuntimeError("Bundle concurrency probe did not reach the expected lock")

    query("""INSERT INTO identity.people(id) VALUES (97011),(97012);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
      ('97011000-0000-4000-8000-000000000001',97011),('97012000-0000-4000-8000-000000000002',97012);
      INSERT INTO operators.operators(id,person_id,state) VALUES (97011,97011,'active');
      INSERT INTO merchants.merchants(id,person_id,state) VALUES (97012,97012,'active')""")
    owner = "'97012000-0000-4000-8000-000000000002'::uuid"
    operator = "'97011000-0000-4000-8000-000000000001'::uuid"
    store = int(query(f"SELECT merchants.create_draft({owner},gen_random_uuid(),'متجر التزامن')"))
    query(f"""SELECT merchants.save_draft({owner},{store},1,'متجر التزامن','عدن','شارع','بقالة','submitted');
      SELECT merchants.review_submission({operator},{store},2,'publish','')""")
    item = int(query(f"SELECT catalog.create_item({owner},{store},gen_random_uuid(),'حليب','قطعة',100,'YER',10,true)"))
    call = f"SELECT catalog.save_bundle_recipe({owner},{store},'97013000-0000-4000-8000-000000000003','حزمة',ARRAY[{item}]::bigint[],ARRAY[2])"
    children = []
    try:
        first = subprocess.Popen([*base, "BEGIN; SET LOCAL application_name='bundle_first'; " + call + "; SELECT pg_sleep(3); COMMIT"],
                                 text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        children.append(first)
        wait_for("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='bundle_first' AND wait_event='PgSleep')")
        second = subprocess.Popen([*base, "SET application_name='bundle_second'; " + call],
                                  text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        children.append(second)
        wait_for("""SELECT EXISTS(SELECT FROM pg_stat_activity a JOIN pg_locks l ON l.pid=a.pid
          WHERE a.application_name='bundle_second' AND l.locktype='advisory' AND NOT l.granted)""")
        a, ae = first.communicate(timeout=15)
        b, be = second.communicate(timeout=15)
        if first.returncode or second.returncode:
            raise RuntimeError(ae + be)
        if json.loads(a.strip()) != json.loads(b.strip()):
            raise AssertionError("Concurrent retries returned different recipes")
        if query(f"SELECT count(*) FROM catalog.bundle_recipes WHERE store_id={store}") != "1":
            raise AssertionError("Concurrent retry created duplicate recipes")
    finally:
        for child in children:
            if child.poll() is None:
                child.kill()
                child.communicate(timeout=10)
