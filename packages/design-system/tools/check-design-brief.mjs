import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { renderDesignBrief } from './export-design-brief.mjs';

const cli = fileURLToPath(import.meta.resolve('@google/design.md'));
const version = spawnSync(process.execPath, [cli, '--version'], { encoding: 'utf8' });
if (version.status !== 0 || !/^(?:\[log\] )?0\.5\.0$/.test(version.stdout.trim())) {
  console.error('Install the locked designmd 0.5.0 workspace dependency.');
  process.exit(1);
}

const directory = mkdtempSync(join(tmpdir(), 'bthwani-design-'));
try {
  const file = join(directory, 'DESIGN.md');
  writeFileSync(file, renderDesignBrief());
  const result = spawnSync(process.execPath, [cli, 'lint', file], { encoding: 'utf8', timeout: 30000 });
  if (result.status !== 0) {
    console.error(result.stderr || result.error || result.stdout || 'designmd lint failed');
    process.exitCode = 1;
  } else {
    const report = JSON.parse(result.stdout);
    console.log(JSON.stringify(report.summary));
    if (report.summary.errors || report.summary.warnings) {
      console.error(JSON.stringify(report.findings, null, 2));
      process.exitCode = 1;
    }
  }
} finally {
  rmSync(directory, { recursive: true, force: true });
}
