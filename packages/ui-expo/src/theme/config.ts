import { defaultConfig } from '@tamagui/config/v6';
import { createTamagui } from 'tamagui';
import { colors } from '@bthwani/design-tokens';
// Retain the installed library's native theme suite. Map the primary action
// used by existing buttons; do not replace neutral or status-color scales.
const action = {
  'background': colors.actionPrimary,
  'background-hover': colors.brandDeep,
  'background-press': colors.brandDeep,
  'background-focus': colors.actionPrimary,
  'background-active': colors.brandDeep,
  'border-color': colors.actionPrimary,
  'border-color-hover': colors.brandDeep,
  'border-color-press': colors.brandDeep,
  'color': colors.textOnAction,
  'color-hover': colors.textOnBrand,
  'color-press': colors.textOnBrand,
  'color-focus': colors.textOnAction,
  'accent-background': colors.actionPrimary,
  'accent-color': colors.textOnAction,
};
const lightAction = {...action, 'border-color-focus': colors.actionPrimary, 'outline-color': colors.actionPrimary};
const darkAction = {...action, 'border-color-focus': colors.brandHighlight, 'outline-color': colors.brandHighlight};
export const config = createTamagui({
  ...defaultConfig,
  themes: {
    ...defaultConfig.themes,
    light_accent: {...defaultConfig.themes.light_accent, ...lightAction},
    dark_accent: {...defaultConfig.themes.dark_accent, ...darkAction},
    // Button selects the relative level2 sub-theme automatically.
    light_accent_level2: {...defaultConfig.themes.light_accent_level2, ...lightAction},
    dark_accent_level2: {...defaultConfig.themes.dark_accent_level2, ...darkAction},
  },
});
type Config = typeof config;
declare module 'tamagui' { interface TamaguiCustomConfig extends Config {} }
