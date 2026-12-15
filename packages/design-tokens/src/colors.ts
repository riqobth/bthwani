// Semantic theme contract: all renderers consume the same roles.
// Neutral surfaces and dark scheme adapted from the inspected Enatega design system;
// light status pairs from Delivery Plus. Existing BTHWANI brand is a candidate,
// not a final identity or a dependency on either reference renderer.
const primitive = {
  white: '#FFFFFF',
  ink: '#18181B',
  inkSecondary: '#52525B',
  paper: '#F7F7F8',
  darkCanvas: '#000000',
  darkSurface: '#18181B',
  darkRaised: '#27272A',
  darkText: '#FAFAFA',
  darkMuted: '#D4D4D8',
  brand: '#12634F',
  brandDeep: '#113D36',
  brandLight: '#96E7BD',
  brandTint: '#D8EEE5',
} as const;

const brand = {
  brand: primitive.brandDeep,
  brandHighlight: primitive.brandLight,
  onBrand: primitive.white,
  onBrandMuted: primitive.brandTint,
} as const;

const light = {
  ...brand,
  canvas: primitive.paper,
  surface: primitive.white,
  elevated: primitive.white,
  tint: primitive.brandTint,
  text: primitive.ink,
  muted: primitive.inkSecondary,
  accent: primitive.brand,
  action: primitive.brand,
  actionPressed: primitive.brandDeep,
  onAction: primitive.white,
  control: primitive.paper,
  border: '#D9D9D9',
  controlBorder: '#71717A',
  focus: primitive.brand,
  focusOnAction: primitive.white,
  disabled: '#E7E7EA',
  disabledText: primitive.inkSecondary,
  success: '#126B34',
  successSurface: '#E8F6EC',
  warning: '#8F5200',
  warningSurface: '#FFF4E0',
  danger: '#9B1222',
  dangerSurface: '#FDF0F1',
  info: '#174CA8',
  infoSurface: '#EAF1FD',
  overlay: 'rgba(0,0,0,0.46)',
  skeleton: '#E7E7EA',
  skeletonHighlight: '#F4F4F5',
} as const;

type ColorRoles = { readonly [K in keyof typeof light]: string };

const dark = {
  ...brand,
  canvas: primitive.darkCanvas,
  surface: primitive.darkSurface,
  elevated: primitive.darkRaised,
  tint: primitive.darkRaised,
  text: primitive.darkText,
  muted: primitive.darkMuted,
  accent: primitive.brandLight,
  action: primitive.brandLight,
  actionPressed: primitive.brandTint,
  onAction: primitive.brandDeep,
  control: primitive.darkRaised,
  border: '#52525B',
  controlBorder: '#A1A1AA',
  focus: primitive.brandLight,
  focusOnAction: primitive.brandDeep,
  disabled: primitive.darkRaised,
  disabledText: primitive.darkMuted,
  success: '#4ADE80',
  successSurface: primitive.darkRaised,
  warning: '#FBBF24',
  warningSurface: primitive.darkRaised,
  danger: '#F87171',
  dangerSurface: primitive.darkRaised,
  info: '#38BDF8',
  infoSurface: primitive.darkRaised,
  overlay: 'rgba(0,0,0,0.72)',
  skeleton: '#202024',
  skeletonHighlight: '#2B2B30',
} as const satisfies ColorRoles;

export const themes = { light, dark } as const;
export type ThemeName = keyof typeof themes;
export type ThemeColorRole = keyof ColorRoles;
export type DesignTheme = ColorRoles;
