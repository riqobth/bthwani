"""Synchronize an isolated browser journey with its synthetic fixture owner."""
import select

from harness import redact_diagnostic


def wait_for_signal(process, expected, timeout=50):
    readable, _, _ = select.select([process.stdout], [], [], timeout)
    if not readable:
        raise RuntimeError(f"Timed out waiting for {expected}")
    line = process.stdout.readline().strip()
    if line != expected:
        diagnostic = redact_diagnostic(process.stderr.read()[-2000:]) if not line else ""
        raise RuntimeError(f"Unexpected browser signal {line!r} while waiting for {expected}. {diagnostic}")


def send_signal(process, signal):
    process.stdin.write(signal + "\n")
    process.stdin.flush()
