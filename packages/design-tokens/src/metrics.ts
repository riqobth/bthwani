// Reference scales: Enatega semantic spacing/type and Delivery Plus 44/52
// control sizes, radii and content width. Use named roles rather than arbitrary
// numerical token keys. Arabic body/heading leading remains generous.
export const spacing = {
  none: 0, xxs: 2, xs: 4, sm: 8, md: 12, lg: 16, xl: 20, xxl: 24, section: 32, page: 64,
} as const;
export const radii = { none: 0, small: 10, control: 12, medium: 14, card: 18, panel: 24, pill: 999 } as const;
export const font = {
  family: 'Readex Pro',
  webFallback: 'system-ui, sans-serif',
  faces: {'400':'ReadexPro_400Regular','600':'ReadexPro_600SemiBold','700':'ReadexPro_700Bold'},
} as const;
export const typography = {
  caption: { fontSize: 12, lineHeight: 18, fontWeight: '400' },
  body: { fontSize: 16, lineHeight: 24, fontWeight: '400' },
  strong: { fontSize: 16, lineHeight: 24, fontWeight: '600' },
  item: { fontSize: 18, lineHeight: 28, fontWeight: '700' },
  section: { fontSize: 22, lineHeight: 32, fontWeight: '700' },
  title: { fontSize: 28, lineHeight: 40, fontWeight: '700' },
  code: { fontSize: 18, lineHeight: 28, fontWeight: '700', letterSpacing: 4 },
  wordmark: { fontSize: 16, lineHeight: 24, fontWeight: '700', letterSpacing: 2 },
} as const;
export const layout = {
  mobile: { maxContent: 800, touchTarget: 44, controlHeight: 52 },
  workspace: { breakpoint: 840, maxContent: 1120, authWidth: 520, splitAuthWidth: 920, tableMinWidth: 680 },
  operator: { controlHeight: 36, fontSize: 14 },
} as const;
export const controlMetrics = {
  minHeight: layout.mobile.controlHeight, minWidth: layout.mobile.touchTarget,
  compactHeight: layout.mobile.touchTarget, quantityInputMinWidth: layout.mobile.touchTarget, radius: radii.control, borderWidth: 2,
  paddingHorizontal: spacing.lg, paddingVertical: spacing.md,
} as const;
export const motion = { fast: 100, standard: 200, slow: 300, feedbackScale: 1.03 } as const;
export const elevation = {
  none: { shadowColor: '#103C2D', shadowOffset: { width: 0, height: 0 }, shadowOpacity: 0, shadowRadius: 0, elevation: 0 },
  card: { shadowColor: '#103C2D', shadowOffset: { width: 0, height: 2 }, shadowOpacity: 0.06, shadowRadius: 6, elevation: 2 },
  raised: { shadowColor: '#103C2D', shadowOffset: { width: 0, height: 6 }, shadowOpacity: 0.1, shadowRadius: 14, elevation: 4 },
  floating: { shadowColor: '#103C2D', shadowOffset: { width: 0, height: 10 }, shadowOpacity: 0.14, shadowRadius: 24, elevation: 8 },
} as const;
