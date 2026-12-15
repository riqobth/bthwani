// Verify the real loaded local font and the actual input renderer, not merely
// a configured CSS family or a successful file export.
async function verifyBrandFont(page,renderer){
 const {font}=await import('../../../packages/design-tokens/src/index.ts');
 const expected=renderer==='operator'?font.family:font.faces['400'];
 const field=page.getByLabel('البريد الإلكتروني');
 await field.waitFor();
 const el=await field.elementHandle();
 await page.waitForFunction(({el,expected})=>{
  const clean=value=>value.trim().replace(/^["']|["']$/g,'');
  const actual=getComputedStyle(el).fontFamily.split(',').map(clean);
  return actual[0]===expected&&Array.from(document.fonts).some(face=>clean(face.family)===expected&&face.status==='loaded');
 },{el,expected},{timeout:15000});
}
module.exports={verifyBrandFont};
