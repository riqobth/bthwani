"""Check the initial governance documents, not product correctness."""
from pathlib import Path
import re
import sys
from urllib.parse import unquote

REQUIRED = (
    "AGENTS.md", "README.md", "SECURITY.md",
    "docs/PRODUCT.md", "docs/ARCHITECTURE.md", "docs/DEVELOPMENT.md",
)
LINK = re.compile(r"\]\(([^)]+)\)")

def check(root):
    root = root.resolve()
    errors = []
    for name in REQUIRED:
        path = root / name
        if not path.is_file() or path.is_symlink():
            errors.append(f"{name}: missing or non-regular authority")
            continue
        try:
            text = path.read_bytes().decode("utf-8")
        except UnicodeError:
            errors.append(f"{name}: invalid UTF-8")
            continue
        if not text.strip() or not text.endswith("\n"):
            errors.append(f"{name}: empty or missing final newline")
        fence = None
        for lineno, line in enumerate(text.splitlines(), 1):
            if line.rstrip() != line:
                errors.append(f"{name}:{lineno}: trailing whitespace")
            marker = re.match(r"^\s*(`{3,}|~{3,})", line)
            if marker:
                token = marker.group(1)
                if fence is None:
                    fence = token
                elif token[0] == fence[0] and len(token) >= len(fence):
                    fence = None
                continue
            if fence or line.startswith(("    ", "\t")):
                continue
            for match in LINK.finditer(line):
                target = match.group(1).strip()
                if not target or target.startswith("#") or re.match(r"^[A-Za-z][A-Za-z0-9+.-]*:", target):
                    continue
                dest = (path.parent / unquote(target.split("#", 1)[0])).resolve()
                if root not in dest.parents and dest != root:
                    errors.append(f"{name}:{lineno}: local link escapes repository")
                elif not dest.exists():
                    errors.append(f"{name}:{lineno}: broken local link {target}")
    return errors

if __name__ == "__main__":
    failures = check(Path(__file__).resolve().parents[1])
    if failures:
        print("\n".join(failures), file=sys.stderr)
        sys.exit(1)
    print("PASS: governance documents and local links (documentation scope only)")
