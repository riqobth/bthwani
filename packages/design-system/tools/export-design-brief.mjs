import { pathToFileURL } from 'node:url';
import { themes } from '../src/tokens/colors.ts';
import { motion, radii, spacing, typography } from '../src/tokens/metrics.ts';
import { fontFamilies } from '../src/tokens/typography-families.ts';

const pixels = (values) => Object.fromEntries(
  Object.entries(values).map(([name, value]) => [name, `${value}px`]),
);

// Read-only projection. The TypeScript tokens remain the design authority.
export function renderDesignBrief() {
  const tokens = {
    name: 'BTHWANI',
    description: 'Derived design guidance for BTHWANI applications.',
    colors: { primary: themes.light.action, ...themes },
    typography: Object.fromEntries(Object.entries(typography).map(([name, value]) => [
      name,
      {
        fontFamily: fontFamilies.readex.family,
        fontSize: `${value.fontSize}px`,
        lineHeight: `${value.lineHeight}px`,
        fontWeight: value.fontWeight,
        ...('letterSpacing' in value ? { letterSpacing: `${value.letterSpacing}px` } : {}),
      },
    ])),
    rounded: pixels(radii),
    spacing: pixels(spacing),
    motion: Object.fromEntries(Object.entries(motion)
      .filter(([name]) => name !== 'feedbackScale')
      .map(([name, duration]) => [name, { duration: `${duration}ms` }])),
  };
  return `---\n${JSON.stringify(tokens, null, 2)}\n---\n\n## Overview\n\nUse BTHWANI's semantic tokens and shared components. Keep Arabic and Latin text legible, support RTL, and respect reduced motion.\n\n## Colors\n\nUse semantic roles for surfaces, text, actions and status. Published appearance overrides are resolved by the application appearance code.\n\n## Typography\n\nReadex Pro is the default. Published appearances can select another supported family.\n\n## Layout\n\nUse the shared spacing scale and preserve accessible touch targets.\n\n## Components\n\nRead packages/ui/src/expo/components and apps/operator/src/ui/theme.ts for renderer mappings. Component specifications are intentionally omitted from this token projection.\n\n## Do's and Don'ts\n\nDo reuse the canonical tokens. Do not introduce independent palettes or component systems.\n`;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.stdout.write(renderDesignBrief());
}
