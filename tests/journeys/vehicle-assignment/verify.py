"""Isolated HTTP and browser qualification for vehicle assignment, policies, holds and activation."""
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


def verify(h, op_admin, op_safety, op_policy, op_assign, op_doc, ungranted, cap_a, cap_b, customer):
    def call(path, actor, method="GET", body=None):
        return h.call(path, method, body, headers=actor.headers if actor else None)

    ctx_path = "/captain/vehicle-assignment-context"
    cdocs_path = "/captain/vehicle-assignment-documents"
    odocs_path = "/operator/fleet/assignment-documents"
    holds_path = "/operator/fleet/registered-vehicle-holds"
    act_path = "/operator/fleet/vehicle-assignment/activation"
    cpol = lambda svc: f"/captain/vehicle-service-policies/{svc}"
    opol = lambda svc: f"/operator/fleet/vehicle-service-policies/{svc}"

    # 1. Authentication & authorization boundaries.
    h.stage = "vehicle assignment auth boundaries"
    h.check("unauthenticated context denied", call(ctx_path, None)[0] == 401)
    h.check("unauthenticated activation denied", call(act_path, None)[0] == 401)
    h.check("customer denied captain context", call(ctx_path, customer)[0] == 404)
    h.check("customer denied operator activation", call(act_path, customer)[0] == 403)
    h.check("captain denied operator activation", call(act_path, cap_a)[0] == 403)
    h.check("captain denied operator policies", call(opol("store"), cap_a)[0] == 403)
    h.check("ungranted operator denied activation", call(act_path, ungranted)[0] == 403)
    h.check("ungranted operator denied docs", call(odocs_path, ungranted)[0] == 403)
    h.check("ungranted operator denied policy read", call(opol("store"), ungranted)[0] == 403)

    # 2. Initial state: gate inactive, no policies published.
    h.stage = "vehicle assignment initial state"
    status, act = call(act_path, op_assign)
    h.check("initial activation inactive at rev 1", status == 200 and act == {"active": False, "revision": 1})
    status, ctx = call(ctx_path, cap_a)
    h.check("initial captain context inactive with no selection",
            status == 200 and ctx["active"] is False and ctx["selection"]["vehicleId"] is None)

    # 3. Register, verify and select a vehicle for Cap A.
    h.stage = "vehicle assignment registry setup"
    status, vehicle = call("/captain/vehicle-registry", cap_a, "POST", {
        "requestId": request_id(), "vehicleType": "car", "plateNumber": "ASSIGN-1",
        "makeModel": "Sedan 2025", "color": "White",
    })
    h.check("captain registers vehicle", status == 200)
    veh_id = vehicle["id"]
    status, reviewed = call(f"/operator/fleet/vehicle-registry/{veh_id}/review", op_doc, "POST", {
        "requestId": request_id(), "revision": vehicle["revision"], "decision": "verified",
        "note": "Verified identity", "identityNamespace": "synthetic_registry", "identityReference": "ASSIGNREF1",
    })
    h.check("operator verifies vehicle identity", status == 200 and reviewed["verificationState"] == "verified")
    status, sel = call("/captain/vehicle-registry/selection", cap_a, "PUT", {
        "requestId": request_id(), "vehicleId": veh_id, "selectionRevision": 0,
    })
    h.check("captain selects verified vehicle", status == 200 and sel["vehicleId"] == veh_id)

    # 4. Separate grant isolation.
    h.stage = "vehicle assignment grant separation"
    store_policy_req = {
        "requestId": request_id(), "version": 0,
        "policy": {"vehicleTypes": ["car", "motorcycle"], "documents": [{"type": "vehicle_registration", "expiry": "inclusive"}], "timeZone": "UTC"},
    }
    h.check("safety officer denied policy publish", call(opol("store"), op_safety, "PUT", store_policy_req)[0] == 403)
    h.check("policy publisher denied activation", call(act_path, op_policy, "POST", {"requestId": request_id(), "revision": 1})[0] == 403)
    h.check("doc reviewer denied hold placement", call(holds_path, op_doc, "POST", {
        "requestId": request_id(), "vehicleId": veh_id, "identityRevision": 1,
        "reason": "Inspection", "returnConditions": "Pass",
    })[0] == 403)

    # 5. Activation blocked before all 3 policies are published.
    h.check("activation blocked without policies",
            call(act_path, op_assign, "POST", {"requestId": request_id(), "revision": 1})[0] == 409)

    # 6. Captain submits vehicle-bound document + exact replay + conflict check.
    h.stage = "vehicle assignment documents"
    doc_payload = {
        "requestId": request_id(), "vehicleId": veh_id, "identityRevision": 1,
        "type": "vehicle_registration", "number": "REG-ASSIGN-001", "expiresOn": "2028-12-31", "revision": 0,
    }
    status, doc = call(cdocs_path, cap_a, "POST", doc_payload)
    h.check("captain submits vehicle registration doc", status == 200 and doc["state"] == "pending")
    h.check("doc submit exact replay", call(cdocs_path, cap_a, "POST", doc_payload) == (200, doc))
    h.check("doc submit conflicting replay rejected",
            call(cdocs_path, cap_a, "POST", {**doc_payload, "number": "OTHER-999"})[0] == 409)
    h.check("other captain cannot read cap_a vehicle docs",
            call(f"{cdocs_path}?vehicleId={veh_id}", cap_b)[0] in (200, 404))
    if call(f"{cdocs_path}?vehicleId={veh_id}", cap_b)[0] == 200:
        h.check("other captain sees empty doc list for foreign vehicle",
                call(f"{cdocs_path}?vehicleId={veh_id}", cap_b)[1]["items"] == [])

    # 7. Browser flow (policies, doc review, safety hold place/release, activation, denied read).
    if os.environ.get("BTHWANI_BROWSER") == "1":
        h.stage = "vehicle assignment browser"
        result = subprocess.run(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/vehicle-assignment/browser.cjs")],
            input=json.dumps([h.url, [cap_a.email, cap_a.password], [op_admin.email, op_admin.password], veh_id]),
            text=True, timeout=180, capture_output=True, check=False,
            env={**os.environ, "BTHWANI_WORKTREE": str(pathlib.Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve())},
        )
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-3000:]))
        receipts = [line for line in result.stdout.splitlines() if line.startswith("{")]
        h.check("browser vehicle assignment flow passed", bool(receipts))
    else:
        # HTTP-only fallback covering the same mutations.
        h.check("operator reviews document", call(f"{odocs_path}/{doc['id']}/review", op_doc, "POST", {
            "requestId": request_id(), "revision": doc["revision"], "decision": "verified", "note": "OK",
        })[0] == 200)
        h.check("publish store policy", call(opol("store"), op_policy, "PUT", store_policy_req)[0] == 200)
        h.check("publish ride policy", call(opol("ride"), op_policy, "PUT", {
            "requestId": request_id(), "version": 0,
            "policy": {"vehicleTypes": ["car"], "documents": [], "timeZone": "UTC", "rideClasses": {"economy": ["car"]}},
        })[0] == 200)
        h.check("publish parcel policy", call(opol("parcel"), op_policy, "PUT", {
            "requestId": request_id(), "version": 0,
            "policy": {"vehicleTypes": ["car", "motorcycle"], "documents": [], "timeZone": "UTC"},
        })[0] == 200)
        h.check("publish shopping policy", call(opol("shopping"), op_policy, "PUT", {
            "requestId": request_id(), "version": 0,
            "policy": {"vehicleTypes": ["car"], "documents": [
                {"type": "vehicle_registration", "expiry": "inclusive"}], "timeZone": "UTC"},
        })[0] == 200)
        status, hold = call(holds_path, op_safety, "POST", {
            "requestId": request_id(), "vehicleId": veh_id, "identityRevision": 1,
            "reason": "Brake inspection", "returnConditions": "Mechanic sign-off",
        })
        h.check("place safety hold", status == 200 and hold["active"] is True)
        h.check("release safety hold", call(f"{holds_path}/{hold['id']}/release", op_safety, "POST", {
            "requestId": request_id(), "revision": hold["revision"], "note": "Passed inspection",
        })[0] == 200)
        h.check("activate gate", call(act_path, op_assign, "POST", {
            "requestId": request_id(), "revision": 1,
        })[0] == 200)

    # 8. Durable readback across roles.
    h.stage = "vehicle assignment durable readback"
    status, act_after = call(act_path, op_assign)
    h.check("gate active at revision 2", status == 200 and act_after == {"active": True, "revision": 2})
    status, ctx_after = call(ctx_path, cap_a)
    h.check("captain context reflects active gate and selected vehicle",
            status == 200 and ctx_after["active"] is True and ctx_after["selection"]["vehicleId"] == veh_id
            and ctx_after["identityRevision"] == 1)
    for svc in ("store", "ride", "parcel", "shopping"):
        st, pol = call(cpol(svc), cap_a)
        h.check(f"captain reads published {svc} policy", st == 200 and pol["version"] >= 1)
    st, doc_after = call(f"{cdocs_path}?vehicleId={veh_id}", cap_a)
    h.check("captain sees verified document",
            st == 200 and any(d["id"] == doc["id"] and d["state"] == "verified" for d in doc_after["items"]))
    st, holds_after = call(f"/captain/vehicle-registry/{veh_id}/assignment-holds", cap_a)
    h.check("captain sees released safety hold history",
            st == 200 and any(hh["active"] is False for hh in holds_after["items"]))

    # 9. Legacy vehicle hold reconciliation.
    h.stage = "vehicle assignment legacy hold reconciliation"
    h.sql(
        "INSERT INTO fulfillment.captain_vehicles(captain_person_id, vehicle_type, plate_number, make_model, color, verification_state, revision) "
        "VALUES (7, 'car', 'ASSIGN-1', 'Sedan 2025', 'White', 'verified', 1);"
    )
    legacy_hold_id = int(h.sql(
        "INSERT INTO fulfillment.vehicle_safety_holds("
        "captain_person_id, place_request_id, placed_by_operator_id, placed_vehicle_revision, "
        "vehicle_type, plate_number, make_model, reason, return_conditions"
        ") VALUES (7, '10000000-0000-4000-8000-000000099901', 2, 1, 'car', 'ASSIGN-1', 'Sedan 2025', "
        "'Legacy check', 'Visual inspection') RETURNING id;"
    ).splitlines()[0])
    reconcile_payload = {
        "requestId": request_id(), "vehicleId": veh_id, "identityRevision": 1,
        "note": "Matched to verified vehicle record",
    }
    h.check("ungranted operator denied legacy reconciliation",
            call(f"/operator/fleet/legacy-vehicle-holds/{legacy_hold_id}/reconcile", ungranted, "POST", reconcile_payload)[0] == 403)
    st, rec = call(f"/operator/fleet/legacy-vehicle-holds/{legacy_hold_id}/reconcile", op_safety, "POST", reconcile_payload)
    h.check("safety officer reconciles legacy hold", st == 200 and rec["legacyHoldId"] == legacy_hold_id and rec["vehicleId"] == veh_id)
    h.check("legacy reconciliation exact replay",
            call(f"/operator/fleet/legacy-vehicle-holds/{legacy_hold_id}/reconcile", op_safety, "POST", reconcile_payload) == (200, rec))


def main():
    worktree = pathlib.Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve()
    with RuntimeHarness(worktree, tmpfs=True) as h:
        h.stage = "vehicle assignment identities"
        op_admin, op_safety, op_policy, op_assign, op_doc, ungranted, cap_a, cap_b, customer = [
            h.register_identity(i) for i in range(1, 10)
        ]
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{op_admin.subject}',1),('{op_safety.subject}',2),('{op_policy.subject}',3),"
            f"('{op_assign.subject}',4),('{op_doc.subject}',5),('{ungranted.subject}',6),"
            f"('{cap_a.subject}',7),('{cap_b.subject}',8),('{customer.subject}',9);"
            "INSERT INTO operators.operators(id,person_id,state) VALUES "
            "(1,1,'active'),(2,2,'active'),(3,3,'active'),(4,4,'active'),(5,5,'active'),(6,6,'active');"
            "INSERT INTO fulfillment.captains(person_id,active) VALUES (7,true),(8,true);"
            "INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label) VALUES ('synthetic_registry','Synthetic registry');"
            # Individual single-role operators for grant isolation checks
            "INSERT INTO fulfillment.vehicle_safety_officers(person_id) VALUES (2);"
            "INSERT INTO fulfillment.vehicle_policy_publishers(person_id) VALUES (3);"
            "INSERT INTO fulfillment.vehicle_assignment_operators(person_id) VALUES (4);"
            "INSERT INTO fulfillment.vehicle_registry_reviewers(person_id) VALUES (5);"
            "INSERT INTO fulfillment.vehicle_assignment_document_reviewers(person_id) VALUES (5);"
            # Combined operator solely for browser UI walkthrough (grants stay unseeded in prod)
            "INSERT INTO fulfillment.vehicle_safety_officers(person_id) VALUES (1);"
            "INSERT INTO fulfillment.vehicle_policy_publishers(person_id) VALUES (1);"
            "INSERT INTO fulfillment.vehicle_assignment_operators(person_id) VALUES (1);"
            "INSERT INTO fulfillment.vehicle_registry_reviewers(person_id) VALUES (1);"
            "INSERT INTO fulfillment.vehicle_assignment_document_reviewers(person_id) VALUES (1);"
        )
        verify(h, op_admin, op_safety, op_policy, op_assign, op_doc, ungranted, cap_a, cap_b, customer)
        print(f"PASS vehicle assignment qualification ({h.checks} checks)", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
