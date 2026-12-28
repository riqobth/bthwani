import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { themes } from '../src/tokens/colors.ts';
import { spacing, typography } from '../src/tokens/metrics.ts';
import { renderDesignBrief } from './export-design-brief.mjs';

test('the locked design checker runs in CI', () => {
  const result = spawnSync(process.execPath, [fileURLToPath(new URL('./check-design-brief.mjs', import.meta.url))], {
    encoding: 'utf8',
    env: { ...process.env, CI: '1' },
    timeout: 30000,
  });
  assert.equal(result.status, 0, result.stderr || result.error?.message);
  const summary = JSON.parse(result.stdout);
  assert.equal(summary.errors, 0);
  assert.equal(summary.warnings, 0);
});

test('the design brief projects current canonical tokens deterministically', () => {
  const brief = renderDesignBrief();
  assert.equal(brief, renderDesignBrief());
  const frontMatter = brief.match(/^---\n([\s\S]*?)\n---\n/);
  assert.ok(frontMatter);
  const tokens = JSON.parse(frontMatter[1]);
  assert.deepEqual(tokens.colors.light, themes.light);
  assert.deepEqual(tokens.colors.dark, themes.dark);
  assert.equal(tokens.colors.primary, themes.light.action);
  for (const [name, value] of Object.entries(spacing)) {
    assert.equal(tokens.spacing[name], `${value}px`);
  }
  for (const [name, value] of Object.entries(typography)) {
    assert.equal(tokens.typography[name].fontSize, `${value.fontSize}px`);
    assert.equal(tokens.typography[name].lineHeight, `${value.lineHeight}px`);
  }
  assert.match(brief, /Arabic and Latin/);
  assert.equal(tokens.components, undefined);
});
