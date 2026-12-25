"""Run the saved registry contract against isolated synthetic identities."""
from pathlib import Path
import os
import sys
import uuid

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/merchant-store-access/qualification"))
from postman_evidence import run_collection  # noqa: E402


def qualify_registry_postman(h, operator, ungranted):
    first, second = h.register_identity(6), h.register_identity(7)
    h.sql(
        "INSERT INTO identity.people(id) VALUES (6),(7);"
        "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
        f"('{first.subject}',6),('{second.subject}',7);"
        "INSERT INTO fulfillment.captains(person_id,active) VALUES (6,true),(7,true);"
    )
    def register(actor, plate):
        status, value = h.call("/captain/vehicle-registry", "POST", {
            "requestId": str(uuid.uuid4()), "vehicleType": "car", "plateNumber": plate,
            "makeModel": "Synthetic", "color": "Blue",
        }, actor.headers)
        h.check("Postman provisional vehicle registered", status == 200)
        return str(value["id"])

    fixture = {
        "baseUrl": h.url, "tokenCaptain": first.token, "tokenOther": second.token,
        "tokenOperator": operator.token, "tokenUngrant": ungranted.token,
        "firstId": register(first, "POSTMAN-FIRST"), "secondId": register(second, "POSTMAN-FIRST"),
        **{key: str(uuid.uuid4()) for key in ("registerKey", "reviewKey", "duplicateKey", "selectionKey", "updateKey")},
    }
    run_collection(Path(os.environ["BTHWANI_POSTMAN"]).resolve(),
                   ROOT / "tests/journeys/contract/vehicle-registry",
                   ROOT / "backend/contracts/http/openapi.json", fixture, h.check)
