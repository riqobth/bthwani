// Semantic theme contract: all renderers consume the same roles.
// Replacement identity candidate: historical Captain Waypoint light/dark
// slate surfaces and blue ramp, historical Customer blue-300/800, Delivery
// Plus parcel gold as a restrained supporting accent. The rejected green
// brand is not retained as a selectable scheme. Status roles remain distinct.
// See the owning #29 reference and acceptance record; no upstream branding assets.
const primitive = {
  white: '#FFFFFF',
  ink: '#101828',
  inkSecondary: '#46536A',
  paper: '#F7F8FA',
  darkCanvas: '#0B1017',
  darkSurface: '#121927',
  darkRaised: '#1A2333',
  darkText: '#F2F5F9',
  darkMuted: '#A8B3C4',
  brand: '#2E63D9',
  brandDeep: '#101828',
  brandLight: '#93C5FD',
  brandTint: '#EFF6FF',
  brandPressed: '#1E40AF',
  supportingGold: '#F2C97E',
  supportingGoldSoft: '#FCF3E3',
  supportingGoldInk: '#4A300A',
} as const;

const brand = {
  brand: primitive.brandDeep,
  brandHighlight: primitive.supportingGold,
  onBrand: primitive.white,
  onBrandMuted: primitive.darkMuted,
} as const;

const light = {
  ...brand,
  highlight: primitive.supportingGoldSoft,
  onHighlight: primitive.supportingGoldInk,
  canvas: primitive.paper,
  surface: primitive.white,
  elevated: primitive.white,
  tint: primitive.brandTint,
  text: primitive.ink,
  muted: primitive.inkSecondary,
  accent: primitive.brand,
  action: primitive.brand,
  actionPressed: primitive.brandPressed,
  onAction: primitive.white,
  control: primitive.paper,
  border: '#E2E8F0',
  controlBorder: '#667085',
  focus: primitive.brand,
  focusOnAction: primitive.white,
  disabled: '#ECEFF3',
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
  skeleton: '#ECEFF3',
  skeletonHighlight: '#F1F4F8',
} as const;

type ColorRoles = { readonly [K in keyof typeof light]: string };

const dark = {
  ...brand,
  highlight: primitive.supportingGold,
  onHighlight: primitive.supportingGoldInk,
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
  border: '#243044',
  controlBorder: '#A8B3C4',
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
  skeleton: '#1A2333',
  skeletonHighlight: '#243044',
} as const satisfies ColorRoles;

export const themes = { light, dark } as const;
export type ThemeName = keyof typeof themes;
export type ThemeColorRole = keyof ColorRoles;
export type DesignTheme = ColorRoles;
