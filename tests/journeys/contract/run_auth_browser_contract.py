"""Self-contained browser session, CSRF, logout, and provider-outage contract journey.

Runs on RuntimeHarness with zero shared global state.
"""

from __future__ import annotations

import http.cookiejar
import json
import os
import pathlib
import secrets
import sys
import urllib.error
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))

from harness import RuntimeHarness  # noqa: E402


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def _browser_opener():
    jar = http.cookiejar.CookieJar()
    return jar, urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar), _NoRedirect())


def _browser_call(opener, origin: str, path: str, method: str = "GET", body=None, *, send_origin: bool = True, custom_origin: str | None = None):
    headers = {"Accept": "application/json"}
    if method != "GET" and send_origin:
        headers["Origin"] = custom_origin or origin
    elif custom_origin:
        headers["Origin"] = custom_origin
    data = None
    if body is not None:
        headers["Content-Type"] = "application/json"
        data = json.dumps(body).encode()
    req = urllib.request.Request(origin + path, data=data, headers=headers, method=method)
    try:
        with opener.open(req, timeout=10) as res:
            return res.status, json.loads(res.read() or b"null")
    except urllib.error.HTTPError as err:
        return err.code, None


def main() -> int:
    worktree = pathlib.Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve()
    with RuntimeHarness(worktree, tmpfs=True) as h:
        h.stage = "seed"
        a = h.register_identity(1)
        b = h.register_identity(2)
        h.sql(
            "INSERT INTO identity.people VALUES (1),(2);"
            "INSERT INTO merchants.stores VALUES(10,'Store A'),(20,'Store B');"
            "INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(1,10),(2,20);"
            f"INSERT INTO identity.identity_links VALUES ('{a.subject}',1),('{b.subject}',2);"
            "INSERT INTO merchants.merchants VALUES (101,1,'active'),(102,2,'active');"
            "INSERT INTO merchants.store_owners VALUES (10,101),(20,102);"
        )

        h.stage = "browser login and HttpOnly cookie"
        jar_a, op_a = _browser_opener()
        jar_b, op_b = _browser_opener()
        h.check("browser unauthenticated Store access denied", _browser_call(op_a, h.url, "/stores")[0] == 401)

        st, flow = _browser_call(op_a, h.url, "/self-service/login/browser")
        h.check("browser login flow available", st == 200 and isinstance(flow, dict))
        csrf = next(n["attributes"]["value"] for n in flow["ui"]["nodes"] if n["attributes"].get("name") == "csrf_token")
        login_body = {"method": "password", "identifier": a.email, "password": a.password, "csrf_token": csrf}
        h.check(
            "cross-origin browser login blocked",
            _browser_call(op_a, h.url, f"/self-service/login?flow={flow['id']}", "POST", login_body, custom_origin="https://evil.example")[0] == 403,
        )
        st, session_res = _browser_call(op_a, h.url, f"/self-service/login?flow={flow['id']}", "POST", login_body)
        h.check("browser A login accepted", st == 200 and isinstance(session_res, dict))
        h.check("browser login does not return native token", "session_token" not in session_res)
        h.check("browser session cookie is HttpOnly", any("ory_kratos_session" in c.name and c.has_nonstandard_attr("HttpOnly") for c in jar_a))
        h.check("browser A scoped list", _browser_call(op_a, h.url, "/stores") == (200, [{"id": 10, "name": "Store A"}]))
        h.check("browser A other store denied", _browser_call(op_a, h.url, "/stores/20")[0] == 404)

        st, flow_b = _browser_call(op_b, h.url, "/self-service/login/browser")
        csrf_b = next(n["attributes"]["value"] for n in flow_b["ui"]["nodes"] if n["attributes"].get("name") == "csrf_token")
        st, _ = _browser_call(op_b, h.url, f"/self-service/login?flow={flow_b['id']}", "POST", {"method": "password", "identifier": b.email, "password": b.password, "csrf_token": csrf_b})
        h.check("browser B login accepted", st == 200)
        h.check("browser B scoped list", _browser_call(op_b, h.url, "/stores") == (200, [{"id": 20, "name": "Store B"}]))

        h.stage = "browser origin required on writes"
        req_id = str(secrets.token_hex(4)) + "-0000-4000-8000-000000000001"
        h.check("foreign browser origin cannot create", _browser_call(op_a, h.url, "/stores", "POST", {"requestId": req_id, "name": "Blocked"}, custom_origin="https://evil.example")[0] == 403)
        h.check("browser origin required on edits", _browser_call(op_a, h.url, "/stores", "POST", {"requestId": req_id, "name": "NoOrigin"}, send_origin=False)[0] == 403)

        h.stage = "browser registration CSRF and no implicit role"
        _, op_reg = _browser_opener()
        st, reg_flow = _browser_call(op_reg, h.url, "/self-service/registration/browser")
        h.check("browser registration flow available", st == 200 and isinstance(reg_flow, dict))
        reg_csrf = next(n["attributes"]["value"] for n in reg_flow["ui"]["nodes"] if n["attributes"].get("name") == "csrf_token")
        reg_body = {"method": "password", "password": secrets.token_urlsafe(30), "traits": {"email": f"self-{secrets.token_hex(4)}@example.invalid"}, "csrf_token": reg_csrf}
        h.check("browser registration validates csrf", _browser_call(op_reg, h.url, f"/self-service/registration?flow={reg_flow['id']}", "POST", {**reg_body, "csrf_token": "wrong"})[0] in (400, 403))
        st, _ = _browser_call(op_reg, h.url, f"/self-service/registration?flow={reg_flow['id']}", "POST", reg_body)
        h.check("same-origin browser registration creates provider session", st == 200)
        h.check("browser self-enrollment grants no role", _browser_call(op_reg, h.url, "/stores")[0] == 403)

        h.stage = "browser logout and provider outage"
        st, logout_flow = _browser_call(op_a, h.url, "/self-service/logout/browser")
        h.check("browser logout flow available", st == 200 and isinstance(logout_flow, dict))
        parsed = urllib.parse.urlparse(logout_flow["logout_url"])
        h.check("logout target same origin", f"{parsed.scheme}://{parsed.netloc}" == h.url and parsed.path == "/self-service/logout")
        st, _ = _browser_call(op_a, h.url, f"{parsed.path}?{parsed.query}")
        h.check("browser logout accepted", st in (200, 204, 302, 303))
        h.check("browser logged-out cookie denied", _browser_call(op_a, h.url, "/stores")[0] == 401)

        st, _ = h.kratos_call("/self-service/logout/api", "DELETE", {"session_token": a.token})
        h.check("API logout accepted", st == 204)
        h.check("logged-out token denied by backend", h.call("/stores", headers=a.headers)[0] == 401)

        h.sql("DELETE FROM identity.identity_links WHERE person_id=2")
        h.check("removed mapping denied", h.call("/stores", headers=b.headers)[0] == 403)

        h.stage = "provider outage"
        h.docker("stop", h.kratos_name)
        h.check("browser provider outage fails closed", _browser_call(op_b, h.url, "/stores")[0] == 503)
        h.check("API provider unavailable fails closed", h.call("/stores", headers=b.headers)[0] == 503)

        print(f"RESULT {h.checks} checks passed", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
