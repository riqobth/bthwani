"""Small decisions for recovering owned local development services."""
from pathlib import Path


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
