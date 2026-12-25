"""Verify the live Customer banner lifecycle against isolated services."""
import json
import os
import pathlib
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))
from harness import RuntimeHarness, redact_diagnostic  # noqa: E402

PNG = "iVBORw0KGgoAAAANSUhEUgAAACAAAAAQCAIAAAD4YuoOAAAAHUlEQVR4nGNQ6ImiKWIYtWDUglELRi0YtWAoWAAATxwMH2Cj2+AAAAAASUVORK5CYII="


def main():
    if os.environ.get("BTHWANI_BROWSER") != "1":
        raise SystemExit("This journey requires BTHWANI_BROWSER=1.")
    started = time.monotonic()
    with RuntimeHarness(ROOT, tmpfs=True) as h:
        operator, merchant = h.register_identity(1), h.register_identity(2)
        h.stage = "banner lifecycle fixture"
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2);"
            f"INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ('{operator.subject}',1),('{merchant.subject}',2);"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (1,1,'active');"
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (2,2,'active');"
        )
        seed = json.loads(h.sql("SELECT content.operator_create_banner('Image seed','','Open','browse','accent','draft',0);"))
        status, seed = h.call(f"/operator/content/banners/{seed['id']}/image", "PUT", {
            "revision": seed["revision"], "base64": PNG, "alt": "Synthetic image",
            "rightsReference": "Synthetic test fixture", "rightsConfirmed": True,
        }, operator.headers)
        h.check("Operator uploads a validated synthetic image", status == 200)
        seed_id = seed["id"]
        h.sql(f"""DO $$ DECLARE b jsonb; img bytea; i integer;
        BEGIN
          SELECT image INTO img FROM content.banner_image_history WHERE banner_id={seed_id} ORDER BY banner_revision DESC LIMIT 1;
          FOR i IN 1..24 LOOP
            b:=content.operator_create_banner('Other banner '||i,'','Open','browse','accent','draft',100);
            b:=content.set_operator_banner_image((b->>'id')::bigint,1,img,'Synthetic image','Synthetic test fixture','{operator.subject}');
            PERFORM content.operator_update_banner((b->>'id')::bigint,(b->>'revision')::bigint,
              'Other banner '||i,'','Open','browse','accent','published',100);
          END LOOP;
        END $$;""")
        banner = json.loads(h.sql("SELECT content.operator_create_banner('Lifecycle banner','','Open','browse','accent','draft',0);"))
        banner = json.loads(h.sql(
            f"SELECT content.set_operator_banner_image({banner['id']},1,"
            f"(SELECT image FROM content.banner_image_history WHERE banner_id={seed_id} ORDER BY banner_revision DESC LIMIT 1),"
            f"'Synthetic image','Synthetic test fixture','{operator.subject}');"
        ))
        banner = json.loads(h.sql(
            f"SELECT content.operator_update_banner({banner['id']},{banner['revision']},"
            "'Lifecycle banner','','Open','browse','accent','published',0);"
        ))
        status, home = h.call("/content/banners")
        h.check("Home publishes the current banner", status == 200 and any(b["id"] == banner["id"] for b in home))
        status, page = h.call("/content/banners/page")
        h.check("First illustrated page includes a continuation", status == 200 and page["items"][0]["id"] == banner["id"] and page["nextBefore"] is not None)
        status, page2 = h.call(f"/content/banners/page?before={page['nextBefore']}")
        h.check("Continuation reads the remaining illustrated banners", status == 200 and bool(page2["items"]) and all(b["id"] < page["nextBefore"] for b in page2["items"]))
        store = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'Campaign store');"))
        h.sql(
            f"SELECT merchants.save_draft('{merchant.subject}',{store},1,'Campaign store','Aden','Main Street','Grocery','submitted');"
            f"SELECT merchants.review_submission('{operator.subject}',{store},2,'publish','');"
        )
        consent = int(h.sql(f"SELECT merchants.set_marketplace_consent('{merchant.subject}',{store},1,true);"))
        h.check("Merchant consents to marketplace publication", consent == 2)
        coupon = json.loads(h.sql(
            f"SELECT promotions.create_store_coupon('{merchant.subject}',{store},'LIFECYCLE','Synthetic discount',"
            "'percent_bps',1000,NULL,0,NULL,true,NULL,NULL);"
        ))
        campaign = json.loads(h.sql(
            f"SELECT promotions.create_campaign('{merchant.subject}',{store},{coupon['id']},'Lifecycle campaign',"
            "clock_timestamp()-interval '1 hour',clock_timestamp()+interval '1 day',true);"
        ))
        campaign = json.loads(h.sql(f"SELECT promotions.feature_campaign('{operator.subject}',{campaign['id']},{campaign['revision']},true);"))
        status, campaigns = h.call("/public/marketing/campaigns/page")
        h.check("Featured campaign is available on its public page", status == 200 and any(c["id"] == campaign["id"] for c in campaigns["items"]))
        h.stage = "banner lifecycle browser"
        result = subprocess.run(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/marketing/banner-lifecycle-browser.cjs")],
            input=json.dumps([h.url, banner["id"], campaign["id"]]), text=True, capture_output=True, timeout=180,
            env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-3500:]))
        print(result.stdout.strip(), flush=True)
        h.check("Customer home and illustrated browser lifecycle passed", True)
        print(f"RESULT {h.checks} checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
