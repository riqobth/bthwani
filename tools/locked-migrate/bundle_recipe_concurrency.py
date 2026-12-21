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


def verify_publication(container):
    """The second command must not overwrite a concurrent publication."""
    base = ["docker", "exec", container, "psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "stores", "-c"]

    def query(statement):
        return subprocess.run([*base, statement], text=True, capture_output=True, check=True, timeout=20).stdout.strip()

    def wait_for(statement):
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            if query(statement) == "t":
                return
            time.sleep(.1)
        raise RuntimeError("Publication concurrency probe did not reach the expected lock")

    store, recipe = query("""SELECT store_id||':'||id FROM catalog.bundle_recipes
      WHERE request_id='97013000-0000-4000-8000-000000000003'""").split(":")
    owner = "'97012000-0000-4000-8000-000000000002'::uuid"
    prefix = f"SELECT catalog.set_bundle_publication({owner},{store},'{recipe}',"
    children = []
    try:
        first = subprocess.Popen([*base, "BEGIN; SET LOCAL application_name='publication_first'; " +
            prefix + "'97014000-0000-4000-8000-000000000004',0,true); SELECT pg_sleep(3); COMMIT"],
            text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        children.append(first)
        wait_for("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='publication_first' AND wait_event='PgSleep')")
        second = subprocess.Popen([*base, "SET application_name='publication_second'; " +
            prefix + "'97015000-0000-4000-8000-000000000005',0,true)"],
            text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        children.append(second)
        wait_for("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='publication_second' AND wait_event_type='Lock')")
        a, ae = first.communicate(timeout=15)
        b, be = second.communicate(timeout=15)
        if first.returncode or second.returncode:
            raise RuntimeError(ae + be)
        if json.loads(a.strip())["revision"] != 1 or b.strip() != "409":
            raise AssertionError("Concurrent publication did not reject the stale revision")
        if query(f"SELECT count(*) FROM catalog.bundle_publication_commands WHERE recipe_id='{recipe}'") != "1":
            raise AssertionError("Concurrent publication recorded an extra command")
    finally:
        for child in children:
            if child.poll() is None:
                child.kill()
                child.communicate(timeout=10)


def verify_assembly(container):
    """Competing assemblies must not consume the same available units twice."""
    base = ["docker", "exec", container, "psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "stores", "-c"]

    def query(statement):
        return subprocess.run([*base, statement], text=True, capture_output=True, check=True, timeout=20).stdout.strip()

    def wait_for(statement):
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            if query(statement) == "t":
                return
            time.sleep(.1)
        raise RuntimeError("Assembly concurrency probe did not reach the expected lock")

    store, recipe = query("""SELECT store_id||':'||id FROM catalog.bundle_recipes
      WHERE request_id='97013000-0000-4000-8000-000000000003'""").split(":")
    owner = "'97012000-0000-4000-8000-000000000002'::uuid"
    output = int(query(f"SELECT catalog.create_item({owner},{store},gen_random_uuid(),'ناتج التجميع','حزمة',500,'YER',0,true)"))
    prefix = f"SELECT inventory.assemble_bundle({owner},{store},"
    suffix = f",'{recipe}',{output},4)"
    children = []
    try:
        first = subprocess.Popen([*base, "BEGIN; SET LOCAL application_name='assembly_first'; " +
            prefix + "'97016000-0000-4000-8000-000000000006'" + suffix + "; SELECT pg_sleep(3); COMMIT"],
            text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        children.append(first)
        wait_for("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='assembly_first' AND wait_event='PgSleep')")
        second = subprocess.Popen([*base, "SET application_name='assembly_second'; " +
            prefix + "'97017000-0000-4000-8000-000000000007'" + suffix],
            text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        children.append(second)
        wait_for("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='assembly_second' AND wait_event_type='Lock')")
        a, ae = first.communicate(timeout=15)
        b, be = second.communicate(timeout=15)
        if first.returncode or second.returncode:
            raise RuntimeError(ae + be)
        receipt = json.loads(a.strip())
        if receipt["bundles"] != 4 or b.strip() != "409":
            raise AssertionError("Competing assemblies did not enforce available stock")
        if query(f"SELECT count(*) FROM inventory.movements WHERE assembly_id='{receipt['requestId']}'") != "2":
            raise AssertionError("Assembly did not record exactly two physical movements")
        if query(f"SELECT available_qty FROM inventory.stock WHERE id=(SELECT stock_id FROM catalog.store_items WHERE id={output})") != "4":
            raise AssertionError("Assembly output was credited incorrectly")
    finally:
        for child in children:
            if child.poll() is None:
                child.kill()
                child.communicate(timeout=10)


def verify_assembly_checkout(container):
    """A checkout reservation and assembly compete for the same physical stock."""
    base = ["docker", "exec", container, "psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "stores", "-c"]

    def query(statement):
        return subprocess.run([*base, statement], text=True, capture_output=True, check=True, timeout=20).stdout.strip()

    def wait_for(statement):
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            if query(statement) == "t":
                return
            time.sleep(.1)
        raise RuntimeError("Assembly and checkout did not reach the expected lock")

    store = int(query("""SELECT store_id FROM catalog.bundle_recipes
      WHERE request_id='97013000-0000-4000-8000-000000000003'"""))
    owner = "'97012000-0000-4000-8000-000000000002'::uuid"
    source = int(query(f"SELECT catalog.create_item({owner},{store},gen_random_uuid(),'مكوّن التزامن','قطعة',100,'YER',10,true)"))
    output = int(query(f"SELECT catalog.create_item({owner},{store},gen_random_uuid(),'ناتج التزامن','حزمة',500,'YER',0,true)"))
    recipe = json.loads(query(f"SELECT catalog.save_bundle_recipe({owner},{store},gen_random_uuid(),'حزمة التزامن',ARRAY[{source}]::bigint[],ARRAY[2])"))["id"]
    checkout = f"SELECT commerce.create_order('97011000-0000-4000-8000-000000000001'::uuid,{store},gen_random_uuid(),ARRAY[{source}]::bigint[],ARRAY[6])"
    assembly = f"SELECT inventory.assemble_bundle({owner},{store},gen_random_uuid(),'{recipe}',{output},3)"
    children = []
    try:
        first = subprocess.Popen([*base, "BEGIN; SET LOCAL application_name='assembly_checkout_first'; " +
            checkout + "; SELECT pg_sleep(3); COMMIT"], text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        children.append(first)
        wait_for("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='assembly_checkout_first' AND wait_event='PgSleep')")
        second = subprocess.Popen([*base, "SET application_name='assembly_checkout_second'; " + assembly],
            text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        children.append(second)
        wait_for("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='assembly_checkout_second' AND wait_event_type='Lock')")
        a, ae = first.communicate(timeout=15)
        b, be = second.communicate(timeout=15)
        if first.returncode or second.returncode:
            raise RuntimeError(ae + be)
        if int(a.strip()) < 1 or b.strip() != "409":
            raise AssertionError("Assembly did not respect a concurrent checkout reservation")
        if query(f"SELECT available_qty FROM inventory.stock WHERE id=(SELECT stock_id FROM catalog.store_items WHERE id={source})") != "4":
            raise AssertionError("Checkout stock was consumed twice")
        if query(f"SELECT available_qty FROM inventory.stock WHERE id=(SELECT stock_id FROM catalog.store_items WHERE id={output})") != "0":
            raise AssertionError("Rejected assembly credited output")
    finally:
        for child in children:
            if child.poll() is None:
                child.kill()
                child.communicate(timeout=10)
