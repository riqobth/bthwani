from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]


def merge_keys(source):
    # YAML mapping keys at the beginning of a line, including sequence entries.
    return re.findall(r"^\s*(?:-\s+)?<<\s*:", source, re.MULTILINE)


class WorkflowYamlTest(unittest.TestCase):
    def test_github_workflows_do_not_use_unsupported_merge_keys(self):
        workflows = ROOT / ".github" / "workflows"
        for workflow in sorted(workflows.glob("*.yml")):
            with self.subTest(workflow=workflow.name):
                self.assertEqual(merge_keys(workflow.read_text()), [])

    def test_merge_key_detection(self):
        self.assertTrue(merge_keys("steps:\n  - <<: *defaults\n"))
        self.assertFalse(merge_keys("steps:\n  - *defaults\n"))
