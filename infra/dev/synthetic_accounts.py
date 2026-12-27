"""Local preview account provisioning. Existing identities and access are preserved."""
import os
import secrets
from uuid import UUID

PERSON_IDS = {"merchant": 1, "operator": 5, "customer": 7101, "captain": 7102}


def provision_accounts(roles, state, merchant_password, register, execute_sql):
    subjects = {}
    statements = []
    for role, person in PERSON_IDS.items():
        if role not in roles:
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
            "captain": f"INSERT INTO fulfillment.captains (person_id,active) VALUES ({person},true);",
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
          END IF;""")
    if statements:
        execute_sql("BEGIN; DO $$ BEGIN" + "".join(statements) + " END $$; COMMIT;")
    return subjects
