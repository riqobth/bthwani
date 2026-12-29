"""Small decisions for recovering owned local development services."""
from pathlib import Path
import subprocess
import time


FORBIDDEN_EXTERNAL_ENV_VARS = ("BTHWANI_FCM_PROJECT_ID",)


def check_local_isolation_env(environ) -> str | None:
    """Reject external delivery configuration in synthetic local development."""
    present = [name for name in FORBIDDEN_EXTERNAL_ENV_VARS if environ.get(name)]
    if present:
        return "Forbidden external configuration in synthetic local mode: " + ", ".join(present)
    return None


def service_start_action(active: bool, ready: bool) -> str:
    """Choose whether startup should launch, reuse, or recover an owned unit."""
    if not active:
        return "start"
    if ready:
        return "reuse"
    return "restart"


def owned_failed_unit(unit_name: str, properties: dict[str, str], runtime_dir: Path) -> bool:
    return (
        properties.get("LoadState") == "loaded"
        and properties.get("ActiveState") == "failed"
        and properties.get("Transient") == "yes"
        and properties.get("FragmentPath") == str(runtime_dir / "systemd/transient" / unit_name)
    )


# PostgreSQL can spend over a minute syncing an interrupted local data directory.
DATABASE_WAIT_SECONDS = 300


def database_start_command(compose):
    return (*compose, "up", "-d", "--wait", "--wait-timeout",
            str(DATABASE_WAIT_SECONDS), "--pull", "never", "db")


def stop_compose(compose, run):
    """Release profile networks and anonymous volumes while retaining named data."""
    run(*compose, "rm", "--stop", "--force", "--volumes")
    run(*compose, "down", "--remove-orphans")


def wait_database_ready(compose, timeout=DATABASE_WAIT_SECONDS):
    """Wait for TCP readiness even when an existing container is still recovering."""
    deadline = time.monotonic() + timeout
    command = (*compose, "exec", "-T", "db", "pg_isready", "-h", "127.0.0.1",
               "-U", "postgres", "-d", "stores", "-t", "2")
    while time.monotonic() < deadline:
        try:
            result = subprocess.run(command, stdout=subprocess.DEVNULL,
                                    stderr=subprocess.DEVNULL, timeout=4)
            if result.returncode == 0:
                return True
        except subprocess.TimeoutExpired:
            pass
        time.sleep(min(1, max(0, deadline - time.monotonic())))
    return False
