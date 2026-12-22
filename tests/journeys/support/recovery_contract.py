"""Real Kratos browser recovery contract checks using synthetic identities only."""

import http.cookiejar
import json
import re
import secrets
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from email import policy
from email.parser import BytesParser


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def browser():
    return urllib.request.build_opener(
        urllib.request.ProxyHandler({}),
        urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()),
        NoRedirect(),
    )


def request(opener, origin, path, method="GET", body=None, headers=None):
    headers = {"Accept": "application/json", **(headers or {})}
    if method == "POST":
        headers.setdefault("Origin", origin)
    if body is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(
        origin + path, method=method, headers=headers,
        data=None if body is None else json.dumps(body).encode(),
    )
    try:
        response = opener.open(req, timeout=10)
    except urllib.error.HTTPError as error:
        response = error
    with response:
        status = response.status
        raw = response.read(1 << 20)
    try:
        return status, json.loads(raw)
    except (ValueError, UnicodeDecodeError):
        return status, None


def csrf(flow):
    try:
        values = [
            node["attributes"]["value"] for node in flow["ui"]["nodes"]
            if node.get("attributes", {}).get("name") == "csrf_token"
        ]
        if len(values) == 1 and isinstance(values[0], str) and values[0]:
            return values[0]
    except (KeyError, TypeError):
        pass
    raise AssertionError("provider returned no unique CSRF token")


def receive_code(sink_url, sink_token, email):
    path = "/messages?" + urllib.parse.urlencode({"to": email})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
    for _ in range(60):
        req = urllib.request.Request(sink_url + path, headers={"Authorization": "Bearer " + sink_token})
        try:
            with opener.open(req, timeout=5) as response:
                message = BytesParser(policy=policy.default).parsebytes(response.read(65536))
            parts = [part.get_content() for part in message.walk() if part.get_content_type() == "text/plain"]
            codes = set(re.findall(r"\b[0-9]{6,12}\b", "\n".join(parts)))
            if len(codes) != 1:
                raise AssertionError("synthetic recovery message has no unique code")
            return codes.pop()
        except urllib.error.HTTPError as error:
            if error.code != 404:
                raise AssertionError("synthetic inbox denied access") from None
            time.sleep(.25)
    raise AssertionError("synthetic recovery delivery timed out")


def verify_recovery_contract(url, kurl, sink_url, sink_token, accounts, check, call, sql):
    """Exercise two disposable registered accounts. Revokes A's prior sessions."""
    a, b = accounts
    if a[0] == b[0] or not all(account[2].endswith("@example.invalid") for account in (a, b)):
        raise AssertionError("distinct synthetic accounts required")
    a_browser, b_browser = browser(), browser()

    def start(opener, kind):
        status, flow = request(opener, url, "/self-service/" + kind + "/browser")
        if status != 200 or not isinstance(flow, dict) or flow.get("type") != "browser":
            raise AssertionError(kind + " browser flow unavailable")
        return flow

    def submit(opener, kind, flow, body, **kwargs):
        return request(opener, url, "/self-service/" + kind + "?flow=" + flow["id"], "POST", body, **kwargs)

    def login(opener, account):
        flow = start(opener, "login")
        status, _ = submit(opener, "login", flow, {
            "method": "password", "identifier": account[2],
            "password": account[3], "csrf_token": csrf(flow),
        })
        if status != 200:
            raise AssertionError("synthetic browser login failed")

    login(a_browser, a)
    login(b_browser, b)
    a_settings, b_settings = start(a_browser, "settings"), start(b_browser, "settings")
    check("settings flows bind each browser identity",
          a_settings.get("identity", {}).get("id") == a[0] and b_settings.get("identity", {}).get("id") == b[0])
    status, foreign = request(a_browser, url, "/self-service/settings/flows?id=" + b_settings["id"])
    check("foreign settings flow cannot disclose B to A",
          status != 200 or not isinstance(foreign, dict) or foreign.get("identity", {}).get("id") != b[0])
    status, _ = submit(a_browser, "settings", b_settings, {
        "method": "password", "password": secrets.token_urlsafe(32), "csrf_token": csrf(a_settings),
    })
    check("foreign settings flow rejects A mutation", status in (400, 401, 403, 404, 422))
    status, login_flow = call(kurl, "/self-service/login/api")
    if status != 200:
        raise AssertionError("synthetic login flow unavailable")
    status, login_result = call(kurl, "/self-service/login?flow=" + login_flow["id"], "POST", {
        "method": "password", "identifier": b[2], "password": b[3],
    })
    check("foreign settings mutation leaves B credentials intact",
          status == 200 and login_result.get("session", {}).get("identity", {}).get("id") == b[0])

    recovery = browser()
    flow = start(recovery, "recovery")
    status, _ = submit(recovery, "recovery", flow, {"method": "code", "email": a[2]})
    check("recovery requires CSRF", status in (400, 403))
    status, _ = submit(recovery, "recovery", flow, {
        "method": "code", "email": a[2], "csrf_token": csrf(flow),
    }, headers={"Origin": "http://evil.invalid"})
    check("recovery rejects foreign origin", status == 403)

    # A failed CSRF check may rotate the provider's browser cookie.
    # Start the comparison with a fresh flow and cookie jar.
    recovery = browser()
    flow = start(recovery, "recovery")
    unknown = browser()
    unknown_flow = start(unknown, "recovery")
    unknown_email = "unknown-" + secrets.token_hex(12) + "@example.invalid"
    status_unknown, ack_unknown = submit(unknown, "recovery", unknown_flow, {
        "method": "code", "email": unknown_email, "csrf_token": csrf(unknown_flow),
    })
    status_known, ack_known = submit(recovery, "recovery", flow, {
        "method": "code", "email": a[2], "csrf_token": csrf(flow),
    })
    def shape(status, data):
        return (status, data.get("state"), data.get("type"),
                [(m.get("id"), m.get("type")) for m in data.get("ui", {}).get("messages", [])]) if isinstance(data, dict) else (status, None)
    if not (status_known == status_unknown == 200 and isinstance(ack_known, dict) and isinstance(ack_unknown, dict)
            and ack_known.get("state") == ack_unknown.get("state") == "sent_email"):
        raise AssertionError("recovery acknowledgment shapes differ: " +
                             repr((shape(status_known, ack_known), shape(status_unknown, ack_unknown))))
    check("known and unknown recovery acknowledgments agree",
          status_known == status_unknown == 200 and isinstance(ack_known, dict) and isinstance(ack_unknown, dict)
          and ack_known.get("state") == ack_unknown.get("state") == "sent_email"
          and ack_known.get("type") == ack_unknown.get("type") == "browser")
    def public_messages(flow):
        return [(item.get("id"), item.get("type"), item.get("text"))
                for item in flow.get("ui", {}).get("messages", [])]
    check("recovery acknowledgment messages do not reveal account existence",
          public_messages(ack_known) == public_messages(ack_unknown))
    code = receive_code(sink_url, sink_token, a[2])
    wrong = "0" * len(code) if code != "0" * len(code) else "1" * len(code)
    status, result = submit(recovery, "recovery", flow, {
        "method": "code", "code": wrong, "csrf_token": csrf(ack_known),
    })
    check("incorrect recovery code cannot create session",
          not (status == 422 and isinstance(result, dict) and result.get("redirect_browser_to")))
    if isinstance(result, dict) and result.get("ui"):
        ack_known = result
    status, result = submit(recovery, "recovery", flow, {
        "method": "code", "code": code, "csrf_token": csrf(ack_known),
    })
    check("valid code establishes settings continuation",
          status == 422 and isinstance(result, dict) and bool(result.get("redirect_browser_to")))
    status, settings = request(recovery, url, "/self-service/settings/browser")
    check("recovered browser remains bound to A",
          status == 200 and isinstance(settings, dict) and settings.get("identity", {}).get("id") == a[0])
    status, result = submit(recovery, "recovery", flow, {
        "method": "code", "code": code, "csrf_token": csrf(ack_known),
    })
    check("reused recovery code cannot establish another session",
          not (status == 422 and isinstance(result, dict) and result.get("redirect_browser_to")))

    # The provider revokes prior sessions on proof of the recovery code.
    check("recovered session survives provider revocation",
          request(recovery, url, "/sessions/whoami")[0] == 200)
    check("previous A session revoked and B unaffected",
          call(kurl, "/sessions/whoami", headers={"X-Session-Token": a[1]})[0] == 401
          and call(kurl, "/sessions/whoami", headers={"X-Session-Token": b[1]})[0] == 200
          and request(b_browser, url, "/sessions/whoami")[0] == 200)

    expired = browser()
    expired_flow = start(expired, "recovery")
    status, expired_sent = submit(expired, "recovery", expired_flow, {
        "method": "code", "email": b[2], "csrf_token": csrf(expired_flow),
    })
    if status != 200:
        raise AssertionError("synthetic expiry challenge unavailable")
    expired_code = receive_code(sink_url, sink_token, b[2])
    # Only the disposable provider database is modified.
    flow_id = str(uuid.UUID(expired_flow["id"]))
    sql("UPDATE selfservice_recovery_flows SET expires_at=now() - interval '1 minute' "
        "WHERE id='" + flow_id + "'", "kratos")
    status, result = submit(expired, "recovery", expired_flow, {
        "method": "code", "code": expired_code, "csrf_token": csrf(expired_sent),
    })
    check("expired recovery flow cannot establish a session",
          not (status == 422 and isinstance(result, dict) and result.get("redirect_browser_to"))
          and request(expired, url, "/sessions/whoami")[0] == 401)
