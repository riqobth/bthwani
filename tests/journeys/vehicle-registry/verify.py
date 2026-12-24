"""Isolated HTTP and browser qualification for the provisional vehicle registry."""
import json
import os
import pathlib
import subprocess
import sys
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))
from harness import RuntimeHarness, redact_diagnostic  # noqa: E402


def request_id():
    return str(uuid.uuid4())


def verify(h, op, ungranted, cap_a, cap_b, customer):
    cpath = "/captain/vehicle-registry"
    opath = "/operator/fleet/vehicle-registry"
    authorities = "/operator/fleet/vehicle-identity-authorities"
    def call(path, actor, method="GET", body=None):
        return h.call(path, method, body, headers=actor.headers if actor else None)
    def details(plate):
        return {"requestId": request_id(), "vehicleType": "car", "plateNumber": plate,
                "makeModel": "Synthetic 2024", "color": "Blue"}
    h.check("unauthenticated registry denied", call(cpath, None)[0] == 401)
    h.check("customer denied Captain registry", call(cpath, customer)[0] == 404)
    h.check("Captain denied Operator registry", call(opath, cap_a)[0] == 403)
    h.check("ungranted Operator denied registry and identity authorities",
            call(opath, ungranted)[0] == 403 and call(authorities, ungranted)[0] == 403)
    h.check("reviewer can see configured authority",
            call(authorities, op) == (200, [{"namespace": "synthetic_registry", "label": "Synthetic registry"}]))
    h.check("empty Captain selection has no authority",
            call(cpath, cap_a) == (200, {"items": [], "more": False, "selection": {"vehicleId": None, "revision": 0}}))

    # The registry and assignment grants belong to independent authorities.
    operator_id = int(h.sql(f"SELECT person_id FROM identity.identity_links WHERE provider_subject='{op.subject}'"))
    h.sql(f"INSERT INTO fulfillment.vehicle_assignment_operators(person_id) VALUES ({operator_id})")
    h.check("independent assignment grant resolves for the registry Operator",
            h.sql(f"SELECT fulfillment.vehicle_assignment_actor('{op.subject}', 'operator')") == str(operator_id))
    activation_status, _ = call("/operator/fleet/vehicle-assignment/activation", op)
    h.check(f"independent assignment read is authorized ({activation_status})", activation_status == 200)
    if os.environ.get("BTHWANI_BROWSER") == "1":
        h.stage = "vehicle registry browser"
        sys.path.insert(0, str(ROOT / "tests/journeys/vehicle-registry"))
        from fixture_control import registry_controls
        with registry_controls(h, operator_id) as control:
            result = subprocess.run(
                [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/vehicle-registry/browser.cjs")],
                input=json.dumps([h.url, [cap_a.email, cap_a.password], [op.email, op.password], control]),
                text=True, timeout=210, capture_output=True, check=False,
                env={**os.environ, "BTHWANI_WORKTREE": str(pathlib.Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve())},
            )
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-3000:]))
        receipts = [line for line in result.stdout.splitlines() if line.startswith("{")]
        h.check("browser registration, review, preference, exact replay and scoped authorization recovery",
                bool(receipts) and json.loads(receipts[-1]).get("accessRecoveryVerified") is True)
        first_id = json.loads(receipts[-1])["vehicleId"]
    else:
        status, vehicle = call(cpath, cap_a, "POST", details("REGISTRY-1"))
        h.check("Captain registers a vehicle", status == 200)
        first_id = vehicle["id"]
        status, _ = call(f"{opath}/{first_id}/review", op, "POST", {
            "requestId": request_id(), "revision": 1, "decision": "verified", "note": "",
            "identityNamespace": "synthetic_registry", "identityReference": "SYNTHETIC1",
        })
        h.check("Operator verifies identity", status == 200)
        h.check("Captain selects verified preference",
                call(cpath + "/selection", cap_a, "PUT",
                     {"requestId": request_id(), "vehicleId": first_id, "selectionRevision": 0})[0] == 200)

    h.stage = "vehicle registry contract"
    status, first_page = call(cpath, cap_a)
    first = first_page["items"][0]
    h.check("durable review and preference readback", status == 200 and first["id"] == first_id
            and first["verificationState"] == "verified" and first_page["selection"]["vehicleId"] == first_id)
    status, second = call(cpath, cap_b, "POST", details("REGISTRY-1"))
    h.check("same plate creates a distinct provisional identity", status == 200 and second["id"] != first_id
            and second["verificationState"] == "pending")
    h.check("Captain read privacy", all(row["id"] != first_id for row in call(cpath, cap_b)[1]["items"])
            and all(row["id"] != second["id"] for row in call(cpath, cap_a)[1]["items"]))
    h.check("Captain cannot select another Captain's vehicle",
            call(cpath + "/selection", cap_b, "PUT", {"requestId": request_id(), "vehicleId": first_id,
                                                       "selectionRevision": 0})[0] == 404)
    h.check("pending vehicle cannot be selected",
            call(cpath + "/selection", cap_b, "PUT", {"requestId": request_id(), "vehicleId": second["id"],
                                                       "selectionRevision": 0})[0] == 409)
    duplicate = {"requestId": request_id(), "revision": second["revision"], "decision": "duplicate",
                 "note": "Synthetic source confirms same identity", "identityNamespace": "synthetic_registry",
                 "identityReference": "SYNTHETIC1", "canonicalVehicleId": first_id}
    h.check("non-reviewer cannot review", call(f"{opath}/{second['id']}/review", ungranted, "POST", duplicate)[0] == 403)
    status, dup = call(f"{opath}/{second['id']}/review", op, "POST", duplicate)
    h.check("authorized duplicate review is attributable", status == 200 and dup["verificationState"] == "duplicate"
            and dup["canonicalVehicleId"] == first_id)
    h.check("duplicate review exact replay",
            call(f"{opath}/{second['id']}/review", op, "POST", duplicate) == (200, dup))
    h.check("conflicting request identity rejected",
            call(f"{opath}/{second['id']}/review", op, "POST", {**duplicate, "note": "Different"})[0] == 409)
    second_private = call(cpath, cap_b)[1]["items"][0]
    h.check("duplicate owner sees no canonical identity or foreign plate",
            second_private["canonicalVehicleId"] is None and second_private["verificationState"] == "duplicate")
    color = {**details(first["plateNumber"]), "vehicleType": first["vehicleType"],
             "makeModel": first["makeModel"], "color": "Green", "revision": first["revision"]}
    status, colored = call(f"{cpath}/{first_id}", cap_a, "PUT", color)
    h.check("color change preserves identity review", status == 200 and colored["verificationState"] == "verified"
            and colored["identityRevision"] == first["identityRevision"])
    changed = {**color, "requestId": request_id(), "revision": colored["revision"], "plateNumber": "REGISTRY-2"}
    status, updated = call(f"{cpath}/{first_id}", cap_a, "PUT", changed)
    h.check("identity changes reset review and selection", status == 200 and updated["verificationState"] == "pending"
            and updated["identityRevision"] == first["identityRevision"] + 1
            and call(cpath, cap_a)[1]["selection"]["vehicleId"] is None)
    h.check("stale revision rejected", call(f"{cpath}/{first_id}", cap_a, "PUT",
            {**changed, "requestId": request_id()})[0] == 409)
    h.check("history and commands retained",
            int(h.sql(f"SELECT count(*) FROM fulfillment.vehicle_registry_history WHERE vehicle_id={first_id}")) >= 4)
    h.check("registry does not authorize dispatch",
            h.sql("SELECT count(*) FROM fulfillment.captain_vehicles") == "0")


    if os.environ.get("BTHWANI_POSTMAN"):
        sys.path.insert(0, str(ROOT / "tests/journeys/vehicle-registry"))
        from postman_fixture import qualify_registry_postman
        qualify_registry_postman(h, op, ungranted)
    else:
        print("NOT RUN optional registry Postman checks (BTHWANI_POSTMAN unset)", flush=True)


def main():
    worktree = pathlib.Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve()
    with RuntimeHarness(worktree, tmpfs=True) as h:
        h.stage = "vehicle registry identities"
        op, ungranted, cap_a, cap_b, customer = [h.register_identity(i) for i in range(1, 6)]
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2),(3),(4),(5);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{op.subject}',1),('{ungranted.subject}',2),('{cap_a.subject}',3),('{cap_b.subject}',4),('{customer.subject}',5);"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (1,1,'active'),(2,2,'active');"
            "INSERT INTO fulfillment.captains(person_id,active) VALUES (3,true),(4,true);"
            "INSERT INTO fulfillment.vehicle_registry_reviewers(person_id) VALUES (1);"
            "INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label) VALUES ('synthetic_registry','Synthetic registry');"
        )
        verify(h, op, ungranted, cap_a, cap_b, customer)
        print(f"PASS vehicle registry qualification ({h.checks} checks)", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
