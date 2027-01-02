"""Local preview account provisioning. Existing identities and access are preserved."""
import os
import secrets
from uuid import UUID

PERSON_IDS = {"merchant": 1, "operator": 5, "customer": 7101, "captain": 7102}


def provision_accounts(roles, state, merchant_password, register, execute_sql, service_scenarios=False):
    subjects = {}
    statements = []
    people = dict(PERSON_IDS)
    if "captain" in roles or service_scenarios:
        people["captain-passenger"] = 971103
    if service_scenarios:
        people["merchant-other"] = 971104
    for role, person in people.items():
        if role not in roles and role not in ("captain-passenger", "merchant-other"):
            continue
        path = state / (role + ".txt")
        if not path.exists():
            password = merchant_password if role == "merchant" else secrets.token_hex(16)
            fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, "w") as f:
                f.write(f"{role}-{state.name}@example.invalid\n{password}\n")
        subject = UUID(str(register(*path.read_text().splitlines())))
        subjects[role] = subject
        grants = {
            "customer": "",
            "captain": f"INSERT INTO fulfillment.captains (person_id,active,service) VALUES ({person},true,'delivery');",
            "captain-passenger": f"INSERT INTO fulfillment.captains (person_id,active,service) VALUES ({person},true,'passenger');",
            "merchant-other": f"INSERT INTO merchants.merchants (id,person_id,state) VALUES ({person},{person},'active');",
            "operator": f"INSERT INTO operators.operators VALUES (201,{person},'active');",
            "merchant": f"""
              INSERT INTO merchants.merchants VALUES (101,{person},'active');
              INSERT INTO merchants.stores VALUES (10,'متجر تجريبي');
              INSERT INTO merchants.store_owners VALUES (10,101);
              INSERT INTO merchants.store_drafts(store_id,request_id,original_name,stage,revision)
                VALUES (10,'00000000-0000-0000-0000-000000000010','متجر تجريبي','draft',1);
              INSERT INTO identity.store_access_grants(person_id,store_id) VALUES ({person},10);""",
        }[role]
        statements.append(f"""
          IF EXISTS (SELECT FROM identity.people WHERE id={person}) THEN
            IF NOT EXISTS (SELECT FROM identity.identity_links WHERE provider_subject='{subject}' AND person_id={person}) THEN
              RAISE EXCEPTION 'Conflicting synthetic {role} identity';
            END IF;
          ELSE
            INSERT INTO identity.people VALUES ({person});
            INSERT INTO identity.identity_links VALUES ('{subject}',{person});
            {grants}
          END IF;
          {f"UPDATE fulfillment.captains SET service='delivery' WHERE person_id={person} AND service IS NULL;" if role=="captain" else ""}""")
    if "captain" in roles or service_scenarios:
        statements.append("""
          INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label)
          VALUES ('synthetic_preview','Synthetic preview') ON CONFLICT DO NOTHING;
          INSERT INTO fulfillment.registered_vehicles(captain_person_id,vehicle_type,plate_number,make_model,color,
            verification_state,identity_namespace,identity_reference)
          SELECT c.person_id,CASE WHEN c.service='delivery' THEN 'motorcycle' ELSE 'car' END,
            'DEMO'||c.person_id::text,'Synthetic','Black','verified','synthetic_preview','CAP'||c.person_id::text
          FROM fulfillment.captains c WHERE c.person_id IN (7102,971103)
            AND NOT EXISTS (SELECT FROM fulfillment.vehicle_registry_selections s
              WHERE s.captain_person_id=c.person_id AND s.vehicle_id IS NOT NULL)
            AND NOT EXISTS (SELECT FROM fulfillment.registered_vehicles v WHERE v.captain_person_id=c.person_id);
          INSERT INTO fulfillment.vehicle_registry_selections(captain_person_id,vehicle_id,revision)
          SELECT v.captain_person_id,v.id,1 FROM fulfillment.registered_vehicles v
          WHERE v.captain_person_id IN (7102,971103) AND v.identity_namespace='synthetic_preview'
          ON CONFLICT DO NOTHING;
        """)
    if statements:
        execute_sql("BEGIN; DO $$ BEGIN" + "".join(statements) + " END $$; COMMIT;")
    return subjects
