const {test}=require('node:test');
const assert=require('node:assert/strict');
const tokens=import('./index.ts');

function luminance(hex){
 const rgb=hex.slice(1).match(/../g).map(x=>parseInt(x,16)/255)
  .map(x=>x<=0.04045?x/12.92:((x+0.055)/1.055)**2.4);
 return rgb[0]*0.2126+rgb[1]*0.7152+rgb[2]*0.0722;
}
function contrast(a,b){
 const values=[luminance(a),luminance(b)].sort((x,y)=>y-x);
 return (values[0]+0.05)/(values[1]+0.05);
}
test('one theme contract and no public primitive palette',async()=>{
 const {themes,...publicApi}=await tokens;
 assert.equal('colors' in publicApi,false);
 assert.deepEqual(Object.keys(themes.light).sort(),Object.keys(themes.dark).sort());
 for(const t of Object.values(themes)){
  for(const [role,value] of Object.entries(t))assert.match(value,role==='overlay'?/^rgba\(/:/^#[0-9A-Fa-f]{6}$/);
 }
 assert.notEqual(themes.light.action,themes.dark.action);
 assert.notEqual(themes.light.action,themes.light.success);
 assert.notEqual(themes.dark.action,themes.dark.success);
 assert.notEqual(themes.light.canvas,themes.dark.canvas);
});

test('semantic foreground/background pairs and actual control boundaries',async()=>{
 const {themes}=await tokens;
 for(const [name,t] of Object.entries(themes)){
  for(const [fg,bg] of [
   ['text','canvas'],['text','surface'],['text','tint'],['text','control'],['text','elevated'],
   ['muted','surface'],['muted','canvas'],['muted','tint'],['disabledText','disabled'],
   ['onAction','action'],['onAction','actionPressed'],['onBrand','brand'],['onBrandMuted','brand'],['onHighlight','highlight'],
   ['brandHighlight','brand'],['accent','surface'],['accent','tint'],['accent','control'],
   ['success','successSurface'],['warning','warningSurface'],['danger','dangerSurface'],['info','infoSurface'],
   ['warning','surface'],['danger','surface'],['warning','canvas'],
  ])assert.ok(contrast(t[fg],t[bg])>=4.5,name+' '+fg+'/'+bg+' '+contrast(t[fg],t[bg]).toFixed(2));
  for(const [fg,bg] of [
   ['controlBorder','surface'],['controlBorder','canvas'],['controlBorder','control'],['controlBorder','tint'],
   ['focus','surface'],['focus','control'],['focusOnAction','action'],['focusOnAction','actionPressed'],
   ['action','canvas'],['action','surface'],['action','tint'],
  ])assert.ok(contrast(t[fg],t[bg])>=3,name+' '+fg+'/'+bg+' '+contrast(t[fg],t[bg]).toFixed(2));
 }
});
test('semantic metrics have coherent scale and platform density',async()=>{
 const {spacing,radii,typography,layout,controlMetrics,motion,elevation,fontFamilies}=await tokens;
 assert.ok(typography.title.fontSize>typography.section.fontSize&&typography.section.fontSize>typography.body.fontSize);
 for(const text of Object.values(typography)){
  assert.ok(text.lineHeight>=text.fontSize*1.3);
  assert.ok(Object.hasOwn(fontFamilies.readex.faces,text.fontWeight));
 }
 assert.ok(spacing.section>spacing.xxl&&spacing.xxl>spacing.lg);
 assert.equal(controlMetrics.radius,radii.control);
 assert.ok(controlMetrics.minHeight>=44&&controlMetrics.minWidth>=44&&controlMetrics.compactHeight>=44);
 assert.ok(layout.operator.controlHeight>=24&&layout.operator.controlHeight<layout.mobile.controlHeight);
 assert.ok(motion.fast<motion.standard&&motion.standard<motion.slow);
 assert.ok(elevation.none.elevation<elevation.card.elevation&&elevation.card.elevation<elevation.raised.elevation&&elevation.raised.elevation<elevation.floating.elevation);
 assert.ok(elevation.none.shadowOpacity<elevation.card.shadowOpacity&&elevation.card.shadowOpacity<elevation.raised.shadowOpacity&&elevation.raised.shadowOpacity<elevation.floating.shadowOpacity);
});

test('application accents preserve contrast and status roles in both schemes',async()=>{
 const {applicationTheme,appearanceAccentPresets,validApplicationAccent,themes,defaultApplicationAccent}=await tokens;
 for(const preset of appearanceAccentPresets){
  assert.equal(validApplicationAccent(preset.hex),true,'preset '+preset.hex);
  for(const mode of ['light','dark']){
   const t=applicationTheme(mode,preset.hex);
   assert.ok(contrast(t.onAction,t.action)>=4.5,mode+' preset '+preset.hex);
  }
 }
 for(const bad of ['#ffff00','red','#000',null])assert.equal(validApplicationAccent(bad),false);
 for(const accent of ['#000000','#FFFFFF','#FFFF00','#00FFFF','#FF00FF','#2455E6','#176344','#B94700','#767676']){
  assert.equal(validApplicationAccent(accent),true,accent);
  for(const mode of ['light','dark']){
   const t=applicationTheme(mode,accent);
   assert.ok(contrast(t.action,t.onAction)>=4.5,mode+' '+accent);
   assert.ok(contrast(t.accent,t.canvas)>=4.5,mode+' '+accent);
   for(const role of ['success','warning','danger','info'])assert.equal(t[role],themes[mode][role]);
  }
 }
 assert.equal(applicationTheme('light',defaultApplicationAccent),themes.light);
 assert.equal(applicationTheme('dark','invalid'),themes.dark);
});

test('arbitrary color selections retain readable semantic pairs',async()=>{
 const {applicationTheme,colorContrast,onColor}=await tokens;
 for(let r=0;r<=255;r+=17)for(let g=0;g<=255;g+=17)for(let b=0;b<=255;b+=17){
  const hex='#'+[r,g,b].map(v=>v.toString(16).padStart(2,'0')).join('').toUpperCase();
  assert.ok(colorContrast(hex,onColor(hex))>=4.5,hex);
  for(const mode of ['light','dark']){
   const t=applicationTheme(mode,hex);
   for(const [fg,bg] of [['onAction','action'],['onAction','actionPressed'],['onBrand','brand'],['onBrand','brandActive'],['accent','canvas']])
    assert.ok(colorContrast(t[fg],t[bg])>=4.5,mode+' '+hex+' '+fg+'/'+bg);
  }
 }
});
