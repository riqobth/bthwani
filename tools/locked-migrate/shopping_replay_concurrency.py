"""Qualify customer-scoped shopping creation with concurrent runtime sessions."""


def verify(sql, writer, finish, wait, sleeping, check):
    site=sql("SELECT id FROM shopping.sites WHERE domain='shopping.example'")
    customer = "'19999201-0000-4000-8000-000000000001'"
    key = "'19999202-0000-4000-8000-000000000001'"
    sql(f"""BEGIN;
      INSERT INTO identity.people(id) VALUES (19999201);
      INSERT INTO geography.cities(id,country_code,name,created_by) VALUES(19999210,'YE','Synthetic 19999210',19999201);
      INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES(19999210,19999210,'Synthetic area 19999210',19999201);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ({customer},19999201);
      COMMIT;""")

    def create(options):
        return (f"SELECT id FROM shopping.create_request_for_site({customer},{key},"
                f"'https://shopping.example/product','{options}',2,jsonb_build_object('kind','manual','serviceAreaId',19999210,'address','Synthetic street','recipientName','Synthetic customer'),{site});")

    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + create("blue") +
                   " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    replay = writer("SET ROLE scope_runtime; " + create("blue"))
    conflict = writer("SET ROLE scope_runtime; " + create("red"))
    a, b, c = finish(first), finish(replay), finish(conflict)
    first_id = next((line.strip() for line in a[1].splitlines() if line.strip().isdigit()), "")
    check("Concurrent shopping creation replays the original request",
          a[0] == b[0] == 0 and bool(first_id) and b[1].strip() == first_id)
    check("Concurrent changed shopping input conflicts without another request",
          c[0] != 0 and "Request key has different input" in c[2] and
          sql("SELECT count(*) FROM shopping.requests WHERE customer_person_id=19999201") == "1")
