import { applicationTheme, typography, fontFallback, fontFamilies, type AppearanceFont, spacing, radii, layout, motion, type ThemeName } from '@bthwani/design-tokens';
import { theme, type ThemeConfig } from 'antd';

// Ant Design derives its implementation-specific aliases from the product
// contract. The renderer owns the mapping, never another palette.
export function operatorTheme(mode:ThemeName,reducedMotion:boolean,accent?:string,appearanceFont:AppearanceFont='readex'):ThemeConfig {
 const t=applicationTheme(mode,accent);
 return {
  algorithm:seed=>({
   ...(mode==='dark'?theme.darkAlgorithm:theme.defaultAlgorithm)(seed),
   // The dark algorithm transforms color seeds. Reassert semantic roles on
   // its derivative, not a second independently selected palette.
   colorPrimary:t.action,colorLink:t.accent,colorSuccess:t.success,
   colorWarning:t.warning,colorError:t.danger,colorInfo:t.info,
  }),
  token:{
   colorPrimary:t.action,colorPrimaryHover:t.accent,colorPrimaryActive:t.actionPressed,
   colorTextLightSolid:t.onAction,colorLink:t.accent,
   colorSuccess:t.success,colorWarning:t.warning,colorError:t.danger,colorInfo:t.info,
   colorSuccessBg:t.successSurface,colorWarningBg:t.warningSurface,colorErrorBg:t.dangerSurface,colorInfoBg:t.infoSurface,
   colorText:t.text,colorTextSecondary:t.muted,colorTextTertiary:t.muted,
   colorTextPlaceholder:t.muted,colorTextDisabled:t.disabledText,
   colorBgBase:t.canvas,colorBgLayout:t.canvas,colorBgContainer:t.surface,colorBgElevated:t.elevated,
   colorBgContainerDisabled:t.disabled,colorBorder:t.controlBorder,colorBorderSecondary:t.border,
   colorFillSecondary:t.control,colorFillTertiary:t.tint,controlOutline:t.focus,
   colorBgMask:t.overlay,
   borderRadius:radii.small,controlHeight:layout.operator.controlHeight,
   fontFamily:fontFamilies[appearanceFont].family+', '+fontFallback,fontSize:layout.operator.fontSize,lineHeight:typography.body.lineHeight/typography.body.fontSize,
   sizeUnit:spacing.xs,sizeStep:spacing.xs,padding:spacing.lg,margin:spacing.lg,
   motion:!reducedMotion,motionDurationFast:motion.fast+'ms',motionDurationMid:motion.standard+'ms',motionDurationSlow:motion.slow+'ms',
  },
  components:{
   Menu:{darkItemBg:t.brand,darkSubMenuItemBg:t.brand,darkItemSelectedBg:t.brandActive,darkItemSelectedColor:t.onBrand,darkItemColor:t.onBrandMuted,darkItemHoverBg:t.brandActive,darkItemHoverColor:t.onBrand},
   Button:{primaryColor:t.onAction,defaultBg:t.surface,defaultColor:t.text,defaultBorderColor:t.controlBorder},
   Layout:{bodyBg:t.canvas,headerBg:t.surface,siderBg:t.surface},
   Input:{activeBorderColor:t.focus,hoverBorderColor:t.focus,activeShadow:'0 0 0 2px '+t.focus},
  }
 };
}
