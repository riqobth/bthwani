"""Verify document changes and reservations serialize on the shared registry."""


def verify(sql, writer, finish, wait, sleeping, check):
    cap = "'19999601-0000-4000-8000-000000000001'"
    publisher = "'19999602-0000-4000-8000-000000000001'"
    reviewer = "'19999603-0000-4000-8000-000000000001'"
    sql(f"""BEGIN;
      INSERT INTO identity.people(id) VALUES(19999601),(19999602),(19999603);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
        ({cap},19999601),({publisher},19999602),({reviewer},19999603);
      INSERT INTO operators.operators(id,person_id,state) VALUES
        (19999602,19999602,'active'),(19999603,19999603,'active');
      INSERT INTO fulfillment.captains(person_id,active,available_until)
        VALUES(19999601,true,now()+interval '1 hour');
      INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label,active)
        VALUES('concurrency_test','Synthetic',true);
      INSERT INTO fulfillment.vehicle_registry_reviewers(person_id,active) VALUES(19999603,true);
      INSERT INTO fulfillment.vehicle_policy_publishers(person_id,active) VALUES(19999602,true);
      INSERT INTO fulfillment.vehicle_assignment_document_reviewers(person_id,active) VALUES(19999603,true);
      DO $$ DECLARE v jsonb; vid bigint; BEGIN
        v:=fulfillment.register_vehicle({cap},gen_random_uuid(),'car','POLICY-101','Synthetic','white');
        vid:=(v->>'id')::bigint;
        PERFORM fulfillment.review_registered_vehicle({reviewer},gen_random_uuid(),vid,
          (v->>'revision')::bigint,'verified','ok','concurrency_test','POLICY101',NULL);
        PERFORM fulfillment.select_registered_vehicle({cap},gen_random_uuid(),vid,0);
        PERFORM fulfillment.publish_vehicle_service_policy({publisher},gen_random_uuid(),'shopping',0,
          '{{"vehicleTypes":["car"],"documents":[{{"type":"vehicle_registration","expiry":"inclusive"}}],"timeZone":"UTC"}}');
      END $$;
      COMMIT;""")
    vehicle = sql("SELECT id FROM fulfillment.registered_vehicles WHERE captain_person_id=19999601")
    selection = sql("SELECT revision FROM fulfillment.vehicle_registry_selections WHERE captain_person_id=19999601")
    submit = (f"SELECT fulfillment.submit_captain_assignment_document({cap},gen_random_uuid(),{vehicle},1,"
              "'vehicle_registration','REG-101',current_date+30,0);")
    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + submit + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    second = writer("SET ROLE scope_runtime; " + submit)
    a, b = finish(first), finish(second)
    check("Concurrent first document submissions cannot create competing records",
          a[0] == 0 and b[0] != 0 and "revision conflict" in b[2]
          and sql("SELECT count(*) FROM fulfillment.assignment_documents WHERE captain_person_id=19999601") == "1")
    doc = sql("SELECT id FROM fulfillment.assignment_documents WHERE captain_person_id=19999601")
    sql(f"SELECT fulfillment.review_assignment_document({reviewer},gen_random_uuid(),{doc},1,'verified','ok')")
    reserve = (f"SELECT fulfillment.reserve_vehicle_assignment('shopping',19999601,1,19999601,"
               f"{vehicle},{selection},1,NULL);")
    revoke = f"SELECT fulfillment.review_assignment_document({reviewer},gen_random_uuid(),{doc},2,'rejected','expired');"
    held = writer("BEGIN; " + reserve + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    review = writer("SET ROLE scope_runtime; " + revoke)
    wait(lambda: sql("SELECT count(*) FROM pg_stat_activity WHERE pid<>pg_backend_pid() "
                     "AND wait_event_type='Lock' AND query LIKE '%review_assignment_document%expired%'") == "1")
    a, b = finish(held), finish(review)
    check("Document rejection waits for a committed reservation", a[0] == b[0] == 0
          and sql(f"SELECT state FROM fulfillment.assignment_documents WHERE id={doc}") == "rejected")
    reservation = sql("SELECT id FROM fulfillment.vehicle_assignment_reservations WHERE kind='shopping' AND task_id=19999601")
    sql(f"SELECT fulfillment.finish_vehicle_assignment('shopping',19999601,{reservation},'cancelled')")
    denied = finish(writer(reserve.replace("19999601,1,19999601", "19999602,1,19999601")))
    check("Rejected document cannot authorize a later reservation", denied[0] != 0
          and "required vehicle document" in denied[2])
    sql(f"SELECT fulfillment.review_assignment_document({reviewer},gen_random_uuid(),{doc},3,'verified','ok')")
    held = writer("BEGIN; SET LOCAL ROLE scope_runtime; " +
                  f"SELECT fulfillment.submit_captain_assignment_document({cap},gen_random_uuid(),{vehicle},1,"
                  "'vehicle_registration','REG-102',current_date+30,4); SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    attempt = writer(reserve.replace("19999601,1,19999601", "19999603,1,19999601"))
    wait(lambda: sql("SELECT count(*) FROM pg_stat_activity WHERE pid<>pg_backend_pid() "
                     "AND wait_event_type='Lock' AND query LIKE '%reserve_vehicle_assignment%19999603%'") == "1")
    a, b = finish(held), finish(attempt)
    check("A pending replacement document fences competing eligibility", a[0] == 0 and b[0] != 0
          and "required vehicle document" in b[2])
