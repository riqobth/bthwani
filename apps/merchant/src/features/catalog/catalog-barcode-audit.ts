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

// Read identifiers only for the selected export file. A failed or stale read
// must prevent sharing a partially populated file.
export async function readCatalogBarcodes(
 ids:readonly number[], read:(id:number)=>Promise<string>, current:()=>boolean
):Promise<string[]>{
 if(ids.length>80||new Set(ids).size!==ids.length)throw Error('limit');
 const result:string[]=new Array(ids.length);
 let next=0,failed=false;
 async function worker(){
  while(!failed&&current()&&next<ids.length){
   const index=next++,id=ids[index];
   if(id===undefined){failed=true;throw Error('id');}
   try{
    const code=await read(id);
    if(code!==''&&!/^[0-9]{14}$/.test(code))throw Error('code');
    result[index]=code;
   }catch(error){failed=true;throw error;}
  }
 }
 await Promise.all(Array.from({length:Math.min(4,ids.length)},worker));
 if(failed||!current()||result.filter(value=>value!==undefined).length!==ids.length)throw Error('incomplete');
 return result;
}
