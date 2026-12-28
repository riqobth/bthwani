import assert from 'node:assert/strict';
import test from 'node:test';
import { themes } from '../src/tokens/colors.ts';
import { spacing, typography } from '../src/tokens/metrics.ts';
import { renderDesignBrief } from './export-design-brief.mjs';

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
