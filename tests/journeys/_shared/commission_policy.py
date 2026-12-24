"""Synthetic-only provisioning and publication for isolated qualification stacks."""
import uuid


def configure_synthetic_commission(call, url, sql, store_id, subject, headers, bps):
    # The fixture owner provisions a scoped grant. Runtime Operators cannot.
    store_id = int(store_id)
    subject = str(uuid.UUID(subject))
    sql(
        "INSERT INTO finance.store_commission_publishers(person_id,store_id) "
        f"SELECT l.person_id,{store_id} FROM identity.identity_links l "
        f"WHERE l.provider_subject='{subject}'::uuid ON CONFLICT DO NOTHING"
    )
    status, policies = call(url, "/operator/commission-policies", headers=headers)
    if status != 200:
        return status, None
    policy = next((p for p in policies if p["storeId"] == store_id), None)
    if policy is None:
        return 404, None
    return call(url, f"/operator/stores/{store_id}/commission-policy", "PUT", {
        "commissionBps": bps, "revision": policy["revision"], "requestId": str(uuid.uuid4()),
    }, headers)
