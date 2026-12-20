// Failed lookups must remain distinct from an empty result. Limit concurrent
// requests to keep a large document from flooding the Store API.
export type BarcodeResult={kind:'found';ids:number[]}|{kind:'unavailable'};
export async function auditCatalogBarcodes(
 codes:readonly string[], lookup:(code:string)=>Promise<number[]>, current:()=>boolean
):Promise<Map<string,BarcodeResult>>{
 const unique=[...new Set(codes)];
 if(unique.length>100)throw Error('limit');
 const results=new Map<string,BarcodeResult>();
 let next=0;
 async function worker(){
  while(current()&&next<unique.length){
   const code=unique[next++]!;
   try{const ids=await lookup(code);if(current())results.set(code,{kind:'found',ids});}
   catch{if(current())results.set(code,{kind:'unavailable'});}
  }
 }
 await Promise.all(Array.from({length:Math.min(4,unique.length)},worker));
 return results;
}
