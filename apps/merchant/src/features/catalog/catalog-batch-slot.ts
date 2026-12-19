import type {CreateCatalogItemInput} from '@bthwani/api-client';
import type {StockTransferStorage} from '../inventory/stock-transfer-slot';

export type CatalogBatch={commands:CreateCatalogItemInput[];completed:number;skipped?:number[]};
const uuid=/^[a-f0-9]{8}-[a-f0-9]{4}-[1-8][a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/;
function validText(value:string,max:number){
 const chars=Array.from(value);
 return value.trim()===value&&chars.length>0&&chars.length<=max&&chars.every(c=>{
  const n=c.codePointAt(0)!;
  return n>=32&&!(n>=127&&n<=159)&&n!==0xfffd;
 });
}
function validCommand(v:CreateCatalogItemInput){
 return !!v&&typeof v==='object'&&Object.keys(v).length===7&&typeof v.requestId==='string'&&uuid.test(v.requestId)&&
  typeof v.title==='string'&&validText(v.title,120)&&typeof v.unit==='string'&&validText(v.unit,40)&&
  Number.isSafeInteger(v.priceMinor)&&v.priceMinor>=0&&typeof v.currency==='string'&&/^[A-Z]{3}$/.test(v.currency)&&
  Number.isInteger(v.stockQty)&&v.stockQty>=0&&v.stockQty<=2147483647&&typeof v.available==='boolean';
}
// Store each command separately to respect native secure storage item limits.
// The manifest is written last. An interrupted checkpoint can safely replay
// the previous command with its original server receipt identity.
export function catalogBatchSlot(scope:string,storeId:number,storage:StockTransferStorage,environment?:string){
 if(!/^[a-f0-9]{64}$/.test(scope)||!Number.isSafeInteger(storeId)||storeId<1)return null;
 const key='bthwani.merchant.catalog-batch.v1.'+(environment?environment+'.':'')+scope+'.'+storeId;
 const rowKey=(id:string,index:number)=>key+'.'+id+'.'+index;
 type Manifest={id:string;count:number;completed:number;skipped?:number[]};
 function manifest():Manifest|null{
  const raw=storage.read(key);
  if(!raw)return null;
  const m=JSON.parse(raw) as Manifest;
  if(!m||!uuid.test(m.id)||!Number.isInteger(m.count)||m.count<1||m.count>100||
   !Number.isInteger(m.completed)||m.completed<0||m.completed>m.count||
   (m.skipped!==undefined&&(!Array.isArray(m.skipped)||m.skipped.some((n,i)=>!Number.isInteger(n)||n<0||n>=m.completed||(i>0&&n<=m.skipped![i-1]!)))))throw Error('invalid');
  return m;
 }
 function read():CatalogBatch|null|'unavailable'{
  try{
   const m=manifest();if(!m)return null;
   const commands:CreateCatalogItemInput[]=[];
   for(let i=0;i<m.count;i++){
    const raw=storage.read(rowKey(m.id,i));if(!raw)return 'unavailable';
    const row=JSON.parse(raw) as CreateCatalogItemInput;
    if(!validCommand(row))return 'unavailable';
    commands.push(row);
   }
   if(commands[0]?.requestId!==m.id||new Set(commands.map(c=>c.requestId)).size!==m.count)return 'unavailable';
   return {commands,completed:m.completed,...(m.skipped?.length?{skipped:m.skipped}:{})};
  }catch{return 'unavailable'}
 }
 function start(commands:CreateCatalogItemInput[]){
  try{
   if(manifest()||!commands.length||commands.length>100||!commands.every(validCommand)||
    new Set(commands.map(c=>c.requestId)).size!==commands.length)return false;
   const id=commands[0]!.requestId;
   for(let i=0;i<commands.length;i++)storage.write(rowKey(id,i),JSON.stringify(commands[i]));
   storage.write(key,JSON.stringify({id,count:commands.length,completed:0}));
   return true;
  }catch{return false}
 }
 function advance(id:string,completed:number){
  try{
   const m=manifest();
   if(!m||m.id!==id||completed!==m.completed+1||completed>m.count)return false;
   storage.write(key,JSON.stringify({...m,completed}));return true;
  }catch{return false}
 }
 // Only the UI may call this after a definitive rejection and explicit confirmation.
 function skip(id:string,completed:number){
  try{
   const m=manifest();
   if(!m||m.id!==id||completed!==m.completed||completed>=m.count)return false;
   storage.write(key,JSON.stringify({...m,completed:completed+1,skipped:[...(m.skipped??[]),completed]}));
   return true;
  }catch{return false}
 }
 function clear(id:string){
  try{
   const m=manifest();if(!m||m.id!==id)return false;
   storage.clear(key);
   for(let i=0;i<m.count;i++){try{storage.clear(rowKey(m.id,i))}catch{}}
   return true;
  }catch{return false}
 }
 return {read,start,advance,skip,clear};
}
