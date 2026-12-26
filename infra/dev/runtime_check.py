"""Bounded, read-only smoke checks for the owned local development preview."""
from dataclasses import dataclass
from http.client import HTTPConnection, HTTPException
import json


@dataclass(frozen=True)
class Probe:
    name: str
    port: int
    path: str
    status: int = 200
    kind: str = "status"
    host: str | None = None


def check_probe(probe: Probe) -> str | None:
    """Return a diagnostic on failure. Never follow redirects or print response data."""
    connection = HTTPConnection("127.0.0.1", probe.port, timeout=3)
    try:
        headers = {"Host": probe.host} if probe.host else {}
        connection.request("GET", probe.path, headers=headers)
        response = connection.getresponse()
        if response.status != probe.status:
            return f"expected HTTP {probe.status}, received {response.status}"
        if probe.kind == "status":
            return None
        content_type = response.getheader("Content-Type", "").split(";", 1)[0].strip().lower()
        if probe.kind == "html":
            if content_type != "text/html" or b"<html" not in response.read(65536).lower():
                return "expected an HTML application page"
        elif probe.kind == "array":
            if content_type != "application/json":
                return "expected a JSON response"
            body = response.read(4 * 1024 * 1024 + 1)
            if len(body) > 4 * 1024 * 1024:
                return "response exceeded the smoke check size limit"
            if not isinstance(json.loads(body), list):
                return "expected a JSON array"
        else:
            return "unknown probe kind"
    except (OSError, HTTPException, ValueError, UnicodeError):
        return "connection failed or response was invalid"
    finally:
        connection.close()
    return None


def smoke_probes(apps, roles, gateway_port, api_port, identity_port, payments_port):
    probes = [
        Probe("identity readiness", identity_port, "/health/ready"),
        Probe("payments health", payments_port, "/health"),
        Probe("public API and database", api_port, "/public/stores", kind="array"),
        Probe("private API denial", api_port, "/stores", status=401),
    ]
    for role in roles:
        app = apps[role]
        probes.append(Probe(f"{role} page", gateway_port, "/", kind="html", host=app["host"]))
    return probes
