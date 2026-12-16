"""Small decisions for recovering owned local development services."""


def service_start_action(active: bool, ready: bool) -> str:
    """Choose whether startup should launch, reuse, or recover an owned unit."""
    if not active:
        return "start"
    if ready:
        return "reuse"
    return "restart"
