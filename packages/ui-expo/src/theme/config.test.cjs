const {test}=require('node:test');
const assert=require('node:assert/strict');

function luminance(hex){
 const rgb=hex.slice(1).match(/../g).map(x=>parseInt(x,16)/255)
  .map(x=>x<=0.04045?x/12.92:((x+0.055)/1.055)**2.4);
 return rgb[0]*0.2126+rgb[1]*0.7152+rgb[2]*0.0722;
}
function contrast(a,b){
 const values=[luminance(a),luminance(b)].sort((x,y)=>y-x);
 return (values[0]+0.05)/(values[1]+0.05);
}
test('canonical product theme preserves readable controls and status in both schemes',async()=>{
 const {colors,themes,spacing,typography,controlMetrics}=await import('@bthwani/design-tokens');
 assert.ok(contrast(colors.textOnAction,colors.actionPrimary)>=4.5);
 assert.ok(contrast(colors.textOnAction,colors.brandDeep)>=4.5);
 for(const [name,t] of Object.entries(themes)){
  for(const [fg,bg] of [['text','canvas'],['text','surface'],['text','tint'],['text','control'],['muted','surface'],['warning','canvas'],['disabledText','disabled']])
   assert.ok(contrast(t[fg],t[bg])>=4.5,name+' '+fg+'/'+bg);
  for(const [fg,bg,minimum] of [
   ['controlBorder','surface',3],['controlBorder','canvas',3],['controlBorder','control',3],
   ['focus','surface',3],['focus','control',3],['focusOnAction','action',3],['focusOnAction','actionPressed',3],
   ['onAction','action',4.5],['onAction','actionPressed',4.5],['onBrand','brand',4.5],
   ['onBrandMuted','brand',4.5],['brandHighlight','brand',4.5],['accent','surface',4.5],
  ])assert.ok(contrast(t[fg],t[bg])>=minimum,name+' '+fg+'/'+bg);
  assert.equal(t.onBrandMuted,colors.textOnBrandMuted,name+' brand foreground must not resolve as surface tint');

 }
 assert.ok(contrast(colors.textOnBrand,colors.brandDeep)>=4.5);
 assert.ok(contrast(colors.textOnBrandMuted,colors.brandDeep)>=4.5);
 assert.ok(typography.title>typography.section&&typography.section>typography.body);
 assert.ok(spacing[6]>spacing[1]);
 assert.ok(controlMetrics.minHeight>=44&&controlMetrics.minWidth>=44);
});
