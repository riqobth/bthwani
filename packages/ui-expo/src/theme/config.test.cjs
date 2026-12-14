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
test('native Tamagui primary action uses canonical colors in light and dark',async()=>{
 const {config}=await import('./config.ts');
 const {colors}=await import('@bthwani/design-tokens');
 for(const name of ['light_accent','dark_accent','light_accent_level2','dark_accent_level2']){
  const t=config.themes[name];
  const value=k=>t[k].val;
  assert.equal(value('background'),colors.actionPrimary);
  assert.equal(value('color'),colors.textOnAction);
  for(const [fg,bg] of [['color','background'],['color-hover','background-hover'],['color-press','background-press'],['color-focus','background-focus']])
   assert.ok(contrast(value(fg),value(bg))>=4.5,name+' '+fg+'/'+bg);
 }
 assert.ok(contrast(colors.textAccent,colors.surfaceRaised)>=4.5);
 assert.ok(contrast(colors.textOnBrand,colors.brandDeep)>=4.5);
 assert.ok(contrast(colors.textOnBrandMuted,colors.brandDeep)>=4.5);
});
