"""Regenerate the shared BTHWANI native and PWA brand assets."""
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parent.parent
subprocess.run(["node", "--experimental-strip-types", str(root / "infra/dev/generate-native-brand.cjs")],
               cwd=root, check=True)
