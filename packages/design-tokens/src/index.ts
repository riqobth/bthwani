// Canonical product color values, independent of the rendering library.
// Preserve existing light-surface values; theme expansion requires visual verification.
const primary = '#12634F';
const white = '#ffffff';
const tint = '#D8EEE5';

export const colors = {
 actionPrimary: primary,
 textAccent: primary,
 surfaceCanvas: '#F3F6F4',
 surfaceOperator: '#f4f7f5',
 surfaceRaised: white,
 surfaceTint: tint,
 borderSubtle: '#e5ece8',
 brandDeep: '#113D36',
 brandHighlight: '#96E7BD',
 textOnAction: white,
 textOnBrand: white,
 textOnBrandMuted: tint,
 warningText: '#713F12',
} as const;
