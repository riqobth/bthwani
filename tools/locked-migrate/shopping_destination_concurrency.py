"""Exercise destination capture and attachment against competing runtime sessions."""


def verify(sql, writer, finish, wait, sleeping, check):
    site=sql("SELECT id FROM shopping.sites WHERE domain='shopping.example'")
    customer = "'19999401-0000-4000-8000-000000000001'"
    key = "'19999402-0000-4000-8000-000000000001'"
    saved = """'{"kind":"saved","addressId":19999410,"addressRevision":"1"}'::jsonb"""
    other = """'{"kind":"manual","serviceAreaId":19999410,"address":"Other street","recipientName":"Name"}'::jsonb"""
    sql(f"""BEGIN;
      INSERT INTO identity.people(id) VALUES(19999401);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES({customer},19999401);
      INSERT INTO geography.cities(id,country_code,name,created_by) VALUES(19999410,'YE','Destination concurrency',19999401);
      INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES(19999410,19999410,'Destination concurrency',19999401);
      INSERT INTO geography.customer_addresses(id,person_id,label,service_area_id,address,recipient_name)
        VALUES(19999410,19999401,'Home',19999410,'Original street','Name');
      COMMIT;""")
    create = f"SELECT id FROM shopping.create_request_for_site({customer},{key},'https://shopping.example/concurrent','',1,{saved},{site});"
    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + create + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    edit = writer("UPDATE geography.customer_addresses SET address='Changed street',revision=2 WHERE id=19999410;")
    replay = writer("SET ROLE scope_runtime; " + create)
    a, b, c = finish(first), finish(edit), finish(replay)
    rid = next((line.strip() for line in a[1].splitlines() if line.strip().isdigit()), "")
    check("Concurrent address edit and creation preserve the captured destination", a[0] == b[0] == c[0] == 0 and bool(rid)
          and c[1].strip() == rid and sql(f"SELECT address FROM shopping.delivery_destinations WHERE request_id={rid}") == "Original street")
    sql(f"INSERT INTO shopping.requests(customer_person_id,product_url,quantity) VALUES(19999401,'https://shopping.example/legacy',1);")
    legacy = sql("SELECT max(id) FROM shopping.requests WHERE customer_person_id=19999401")
    manual = """'{"kind":"manual","serviceAreaId":19999410,"address":"First street","recipientName":"Name"}'::jsonb"""
    attach = f"SELECT shopping.attach_destination({customer},{legacy},1,{manual});"
    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + attach + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    replay = writer("SET ROLE scope_runtime; " + attach)
    conflict = writer(f"SET ROLE scope_runtime; SELECT shopping.attach_destination({customer},{legacy},1,{other});")
    a, b, c = finish(first), finish(replay), finish(conflict)
    check("Concurrent destination attachment replays the original selection", a[0] == b[0] == 0 and b[1].strip() == "2"
          and sql(f"SELECT address FROM shopping.delivery_destinations WHERE request_id={legacy}") == "First street")
    check("Competing destination attachment conflicts", c[0] != 0 and "Destination already bound" in c[2])
    op = "'19999403-0000-4000-8000-000000000001'"
    sql(f"""BEGIN;
      INSERT INTO identity.people(id) VALUES(19999402);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES({op},19999402);
      INSERT INTO operators.operators(id,person_id,state) VALUES(19999402,19999402,'active');
      INSERT INTO shopping.grants(person_id,capability) VALUES(19999402,'sourcing_manage');
      INSERT INTO shopping.requests(customer_person_id,product_url,quantity,state,accepted_quote_revision,revision)
        VALUES(19999401,'https://shopping.example/legacy-accepted',1,'accepted',1,3);
      INSERT INTO shopping.quotes(request_id,revision,currency,product_minor,expires_at,estimated_delivery_at,accepted_at,created_by)
        SELECT id,1,'USD',100,now()+interval '1 hour',now()+interval '1 day',now(),19999402
        FROM shopping.requests WHERE product_url='https://shopping.example/legacy-accepted';
      COMMIT;""")
    accepted = sql("SELECT id FROM shopping.requests WHERE product_url='https://shopping.example/legacy-accepted'")
    attach = f"SELECT shopping.attach_destination({customer},{accepted},3,{other});"
    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + attach + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    purchase = writer(f"SET ROLE scope_runtime; SELECT shopping.begin_purchase({op},{accepted},3,gen_random_uuid());")
    a, b = finish(first), finish(purchase)
    check("Attachment invalidates historical consent before a competing purchase", a[0] == 0 and b[0] != 0
          and sql(f"SELECT state||':'||coalesce(accepted_quote_revision::text,'none') FROM shopping.requests WHERE id={accepted}") == "draft:none"
          and sql(f"SELECT count(*) FROM shopping.purchase_attempts WHERE request_id={accepted}") == "0")
