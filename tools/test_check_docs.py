"""Regression coverage for the bounded bootstrap documentation checker."""
import importlib.util
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("check_docs", Path(__file__).with_name("check-docs.py"))
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)


class DocumentationChecks(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        for name in checker.REQUIRED:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("# Title\n\nDocument body.\n", encoding="utf-8")
        self.doc = self.root / "AGENTS.md"

    def append(self, extra):
        self.doc.write_text(self.doc.read_text(encoding="utf-8") + extra, encoding="utf-8")

    def rejects(self, reason):
        errors = checker.check(self.root)
        self.assertTrue(any(reason in error for error in errors), errors)

    def test_valid_authorities(self):
        self.assertEqual(checker.check(self.root), [])

    def test_missing_required_document(self):
        self.doc.unlink()
        self.rejects("missing, non-regular or outside authority")

    def test_invalid_utf8(self):
        self.doc.write_bytes(b"\xff\n")
        self.rejects("invalid UTF-8")

    def test_missing_final_newline(self):
        self.doc.write_text("# Title\n\nBody", encoding="utf-8")
        self.rejects("missing final newline")

    def test_heading_only_is_not_a_document_body(self):
        self.doc.write_text("# Title\n\n## Empty section\n", encoding="utf-8")
        self.rejects("missing document body")

    def test_trailing_whitespace(self):
        self.append("bad  \n")
        self.rejects("trailing whitespace")

    def test_missing_local_link(self):
        self.append("[bad](absent.md)\n")
        self.rejects("broken local link")

    def test_escaping_local_link(self):
        self.append("[bad](../outside.md)\n")
        self.rejects("local link escapes repository")

    def test_missing_same_document_anchor(self):
        self.append("[bad](#absent)\n")
        self.rejects("broken local heading anchor")

    def test_missing_other_document_anchor(self):
        self.append("[bad](docs/PRODUCT.md#absent)\n")
        self.rejects("broken local heading anchor")

    def test_valid_local_anchor_and_duplicate(self):
        self.append("## Repeated Heading\n\nBody.\n\n## Repeated Heading\n\nBody.\n[one](#repeated-heading)\n[two](#repeated-heading-1)\n[product](docs/PRODUCT.md#title)\n")
        self.assertEqual(checker.check(self.root), [])

    def test_unclosed_fence_does_not_hide_document_error(self):
        self.append("\x60\x60\x60\n[bad](absent.md)\n")
        self.rejects("unclosed fenced block")

    def test_closed_fences_and_inline_code_do_not_create_links(self):
        self.append("~~~md\n[example](absent.md)\n~~~\n\x60[example](absent.md)\x60\n")
        self.assertEqual(checker.check(self.root), [])

    def test_nonclosing_marker_with_text(self):
        self.append("~~~md\n~~~not-a-closer\n")
        self.rejects("unclosed fenced block")

    def test_mixed_code_runs_preserve_visible_links(self):
        line = "``a ` [hidden](absent.md) b`` [visible](missing.md) `unclosed"
        self.assertEqual(checker.scan(line)[1], [(1, "missing.md")])

    def test_long_delimiters_and_heading_suffix(self):
        ticks = "`" * 10000
        text = f"## Heading   ###   \n{ticks}md\n[hidden](bad)\n{ticks}\nBody."
        self.assertEqual(checker.scan(text), ({"heading"}, [], True, None))
        line = f"Body {ticks} [visible](missing.md)"
        self.assertEqual(checker.scan(line)[1], [(1, "missing.md")])

    def test_short_fence_cannot_close_longer_block(self):
        self.assertEqual(checker.scan("~~~~md\n~~~\nBody.")[3], 1)

    def test_simple_links_preserve_supported_matching(self):
        import itertools
        import re
        reference = re.compile(r"\]\(([^)]+)\)")
        for length in range(7):
            for parts in itertools.product(("]", "(", ")", "a", " "), repeat=length):
                line = "".join(parts)
                self.assertEqual(list(checker.inline_links(line)),
                                 [m[1].strip() for m in reference.finditer(line)])

    def test_many_unterminated_link_openers(self):
        line = "Body " + "](" * 100000
        self.assertEqual(list(checker.inline_links(line)), [])
        self.assertEqual(list(checker.inline_links("](valid.md)" + line)), ["valid.md"])

    def test_external_links_outside_scope(self):
        self.append("[external](https://example.invalid/missing)\n")
        self.assertEqual(checker.check(self.root), [])

    def test_authority_symlink_rejected(self):
        self.doc.unlink()
        self.doc.symlink_to(self.root / "README.md")
        self.rejects("missing, non-regular or outside authority")


if __name__ == "__main__":
    unittest.main()
