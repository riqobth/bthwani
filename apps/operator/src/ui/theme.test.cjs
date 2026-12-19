const {test}=require('node:test');
const assert=require('node:assert/strict');
test('Ant Design resolves the actual canonical scheme, state and density roles',async()=>{
 const {operatorTheme}=await import('./theme.ts');
 const {themes,layout,radii,fontFamilies,fontFallback}=await import('@bthwani/design-tokens');
 const {theme}=require('antd');
 for(const mode of ['light','dark']){
  const t=themes[mode];
  const config=operatorTheme(mode,true);
  const actual=theme.getDesignToken(config);
  for(const [k,role] of Object.entries({
   colorPrimary:'action',colorPrimaryActive:'actionPressed',colorText:'text',
   colorTextSecondary:'muted',colorTextPlaceholder:'muted',colorTextDisabled:'disabledText',colorTextLightSolid:'onAction',colorSuccess:'success',
   colorWarning:'warning',colorError:'danger',colorInfo:'info',colorBgContainer:'surface',
   colorBgLayout:'canvas',colorBgElevated:'elevated',colorBorder:'controlBorder',
   colorSuccessBg:'successSurface',colorErrorBg:'dangerSurface',
  }))assert.equal(actual[k].toLowerCase(),t[role].toLowerCase(),mode+' '+k);
  assert.equal(actual.fontFamily,fontFamilies.readex.family+', '+fontFallback);
  assert.equal(actual.borderRadius,radii.small);
  assert.equal(actual.controlHeight,layout.operator.controlHeight);
  assert.equal(actual.motion,false);
  assert.equal(theme.getDesignToken(operatorTheme(mode,false)).motion,true);
 }
});
