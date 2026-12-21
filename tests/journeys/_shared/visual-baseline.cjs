const assert=require('node:assert/strict');
const fs=require('node:fs');

async function assertVisualBaseline(locator,filename) {
 const png=await locator.screenshot({animations:'disabled'});
 if(process.env.BTHWANI_UPDATE_VISUAL_BASELINE==='1') {
  fs.writeFileSync(filename,png);
  return png;
 }
 const expected=fs.readFileSync(filename);
 const difference=await locator.page().evaluate(async ([a,b])=>{
  const pixels=async src=>{
   const image=new Image();image.src='data:image/png;base64,'+src;await image.decode();
   const canvas=document.createElement('canvas');canvas.width=image.width;canvas.height=image.height;
   const ctx=canvas.getContext('2d');ctx.drawImage(image,0,0);
   return {width:image.width,height:image.height,data:ctx.getImageData(0,0,image.width,image.height).data};
  };
  const x=await pixels(a),y=await pixels(b);
  if(x.width!==y.width||x.height!==y.height)return 1;
  let changed=0;
  for(let i=0;i<x.data.length;i+=4) {
   if(Math.max(...[0,1,2].map(c=>Math.abs(x.data[i+c]-y.data[i+c])))>20)changed++;
  }
  return changed/(x.data.length/4);
 },[expected.toString('base64'),png.toString('base64')]);
 assert.ok(difference<=0.005,'Visual difference for '+filename+': '+difference);
 return png;
}
module.exports={assertVisualBaseline};
