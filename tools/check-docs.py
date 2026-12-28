"""Bounded checks for the required Markdown authorities and module ownership.
These checks do not establish semantic acceptance.

Recognizes plain ATX headings, fenced blocks and simple inline local links.
It is not a general Markdown parser or external link checker.
"""
from pathlib import Path
import re
import sys
from urllib.parse import unquote

REQUIRED = (
    "AGENTS.md", "README.md", "SECURITY.md",
    "docs/PRODUCT.md", "docs/BTHWANI-PRODUCT-AUDIT.ar.md",
    "docs/ARCHITECTURE.md", "docs/DEVELOPMENT.md",
    "docs/audits/STORE-DISCOVERY-STRATEGY.ar.md", "docs/audits/REFERENCE-INVENTORY.ar.md",
    "docs/third-party/expo-native-qualification.md", "THIRD_PARTY_NOTICES.md",
)
TICKS = re.compile(r"`+")
FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})")
HEADING = re.compile(r"^ {0,3}#{1,6}[ \t]")
SCHEME = re.compile(r"^[A-Za-z][A-Za-z0-9+.-]*:")


def inside(root, path):
    return path == root or root in path.parents


def outside_code(line):
    """Pair runs of equal length, leaving unmatched delimiters visible."""
    runs = list(TICKS.finditer(line))
    next_run = {}
    spans = {}
    for run in reversed(runs):
        width = run.end() - run.start()
        if width in next_run:
            spans[run.start()] = next_run[width]
        next_run[width] = run.end()
    start = 0
    for left in reversed(spans):
        if left >= start:
            yield line[start:left]
            start = spans[left]
    yield line[start:]


def inline_links(segment):
    """Recognize simple inline targets without repeated suffix searches."""
    start = 0
    while True:
        left = segment.find("](", start)
        if left < 0:
            return
        right = segment.find(")", left + 2)
        if right < 0:
            return
        if right > left + 2:
            yield segment[left + 2:right].strip()
        start = right + 1


def scan(text):
    """Collect plain heading anchors, inline links and basic body/fence facts."""
    anchors = set()
    links = []
    fence = None
    fence_start = None
    has_body = False
    for lineno, line in enumerate(text.splitlines(), 1):
        marker = FENCE.match(line)
        if fence is not None:
            if marker and marker[1][0] == fence[0] and len(marker[1]) >= len(fence) and not line[marker.end():].strip():
                fence = None
                fence_start = None
            continue
        if marker:
            fence = marker[1]
            fence_start = lineno
            continue
        if line.startswith(("    ", "\t")):
            continue
        heading = HEADING.match(line)
        if heading:
            label = line[heading.end():].rstrip().rstrip("#").strip().lower()
            stem = re.sub(r"[^\w -]", "", label).replace(" ", "-")
            if stem:
                anchor = stem
                suffix = 1
                while anchor in anchors:
                    anchor = f"{stem}-{suffix}"
                    suffix += 1
                anchors.add(anchor)
        elif line.strip() and not re.fullmatch(r"\s*([-*_])(?:\s*\1){2,}\s*", line):
            has_body = True
        for segment in outside_code(line):
            links.extend((lineno, target) for target in inline_links(segment))
    return anchors, links, has_body, fence_start


def check_ownership(root, text):
    """Ensure the canonical ownership table covers the current backend modules."""
    heading = "## Canonical ownership\n"
    if heading not in text:
        return ["docs/ARCHITECTURE.md: missing canonical ownership section"]
    section = text.split(heading, 1)[1].split("\n## ", 1)[0]
    entries = re.findall(r"^\| `([a-z][a-z0-9_]*)` \|", section, re.MULTILINE)
    modules_dir = root / "backend/internal/modules"
    if not modules_dir.is_dir():
        return ["backend/internal/modules: missing module directory"]
    modules = {path.name for path in modules_dir.iterdir() if path.is_dir()}
    listed = set(entries)
    errors = []
    if len(entries) != len(listed):
        errors.append("docs/ARCHITECTURE.md: duplicate module ownership entries")
    for name in sorted(modules - listed):
        errors.append(f"docs/ARCHITECTURE.md: missing module ownership for {name}")
    for name in sorted(listed - modules):
        errors.append(f"docs/ARCHITECTURE.md: unknown module ownership {name}")
    return errors


def check(root):
    root = root.resolve()
    errors = []
    documents = {}
    for name in REQUIRED:
        path = root / name
        if path.is_symlink() or not path.is_file() or not inside(root, path.resolve()):
            errors.append(f"{name}: missing, non-regular or outside authority")
            continue
        try:
            text = path.read_bytes().decode("utf-8")
        except UnicodeError:
            errors.append(f"{name}: invalid UTF-8")
            continue
        except OSError:
            errors.append(f"{name}: unreadable authority")
            continue
        if name == "docs/ARCHITECTURE.md":
            errors.extend(check_ownership(root, text))
        if not text.strip() or not text.endswith("\n"):
            errors.append(f"{name}: empty or missing final newline")
        for lineno, line in enumerate(text.splitlines(), 1):
            if line.rstrip() != line:
                errors.append(f"{name}:{lineno}: trailing whitespace")
        anchors, links, has_body, fence_start = scan(text)
        if not has_body:
            errors.append(f"{name}: missing document body")
        if fence_start is not None:
            errors.append(f"{name}:{fence_start}: unclosed fenced block")
        documents[path.resolve()] = (anchors, links)

    for path, (anchors, links) in documents.items():
        name = path.relative_to(root)
        for lineno, target in links:
            if not target or SCHEME.match(target) or target.startswith("//"):
                continue
            relative, sep, fragment = target.partition("#")
            dest = (path.parent / unquote(relative)).resolve() if relative else path
            if not inside(root, dest):
                errors.append(f"{name}:{lineno}: local link escapes repository")
            elif not dest.exists():
                errors.append(f"{name}:{lineno}: broken local link {target}")
            elif sep and fragment and dest.suffix.lower() == ".md" and dest.is_file():
                if dest in documents:
                    target_anchors = documents[dest][0]
                else:
                    try:
                        target_anchors = scan(dest.read_text(encoding="utf-8"))[0]
                    except (OSError, UnicodeError):
                        errors.append(f"{name}:{lineno}: unreadable anchor target {relative}")
                        continue
                if unquote(fragment) not in target_anchors:
                    errors.append(f"{name}:{lineno}: broken local heading anchor {target}")
    return errors


if __name__ == "__main__":
    failures = check(Path(__file__).resolve().parents[1])
    if failures:
        print("\n".join(failures), file=sys.stderr)
        sys.exit(1)
    print("PASS: required governance documents, local links and backend ownership coverage")
