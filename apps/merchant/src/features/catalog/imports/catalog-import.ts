import { measuredPriceMinor, normalizeGTIN, parseIntegerInput, type CatalogItem, type CatalogueVariant, type CatalogueOfferInput, type CatalogueImportJob } from '@bthwani/api-client';
import type { CommandStorage } from '../../../commands/command-slot';

export const importFields=['title','unit','priceMinor','currency','stockQty','available','gtin','packKind','baseAmount','rateMinor'] as const;
export type ImportField=typeof importFields[number];
export type ImportMapping=Record<ImportField,number>;
export type ImportTable={headers:string[];rows:string[][];mapping:ImportMapping};
const aliases:Record<ImportField,string[]>={
 title:['title','name','اسم المنتج','الاسم'],unit:['unit','وحدة البيع','الوحدة'],
 priceMinor:['priceminor','السعر بالوحدة الصغرى'],currency:['currency','العملة'],
 stockQty:['stockqty','stock','المخزون'],available:['available','التوفر'],
 gtin:['gtin','barcode','الباركود'],packKind:['packkind','نوع القياس'],
 baseAmount:['baseamount','مقدار العبوة'],rateMinor:['rateminor','سعر الوحدة المرجعية']
};

export function parseOfferCSV(text:string):ImportTable{
 let bytes=0;for(const c of text){const n=c.codePointAt(0)??0;bytes+=n<128?1:n<2048?2:n<65536?3:4;}
 if(bytes>65536)throw Error('الحد الأقصى للملف 64 KiB.');
 const input=text.replace(/^\uFEFF/,'');
 const rows:string[][]=[];let row:string[]=[],field='',quoted=false,closed=false;
 const endField=()=>{row.push(field);field='';closed=false;if(row.length>32)throw Error('أعمدة كثيرة جدًا.')};
 const endRow=()=>{endField();rows.push(row);row=[];if(rows.length>202)throw Error('الحد الأقصى 100 صف.')};
 for(let i=0;i<input.length;i++){
  const c=input[i];
  if(quoted){if(c==='"'&&input[i+1]==='"'){field+='"';i++}else if(c==='"'){quoted=false;closed=true}else field+=c}
  else if(c===',')endField();
  else if(c==='\r'||c==='\n'){if(c==='\r'&&input[i+1]==='\n')i++;endRow()}
  else if(closed||c==='"'&&field!=='')throw Error('تنسيق CSV غير صالح.');
  else if(c==='"')quoted=true;
  else field+=c;
 }
 if(quoted)throw Error('تنسيق CSV غير صالح.');
 if(field||row.length||closed)endRow();
 return offerTableFromRows(rows);
}
export function offerTableFromRows(rows:string[][]):ImportTable{
 const headers=rows[0];
 if(!headers?.length||headers.length>32||headers.some(h=>!h.trim())||
  new Set(headers.map(h=>h.trim().toLowerCase())).size!==headers.length)throw Error('أضف عناوين الأعمدة.');
 const data=rows.slice(1).filter(r=>r.some(c=>c.trim()!==''));
 if(!data.length||data.length>100||data.some(r=>r.length!==headers.length))throw Error('تحقق من عدد الصفوف والأعمدة.');
 const mapping=Object.fromEntries(importFields.map(k=>[k,headers.findIndex(h=>aliases[k].includes(h.trim().toLowerCase()))])) as ImportMapping;
 return {headers,rows:data,mapping};
}
export function workbookOfferTable(rows:string[][]):ImportTable{
 const width=rows[0]?.length??0;
 if(rows.some(r=>r.length>width))throw Error('تحقق من عدد الأعمدة.');
 return offerTableFromRows(rows.map(r=>[...r,...Array<string>(width-r.length).fill('')]));
}

type PackMeasurement=NonNullable<CatalogueOfferInput['measurement']>;
export type ImportRow={line:number;title:string;unit:string;priceMinor:number;currency:string;stockQty:number;available:boolean;gtin:string;error:string;measurement?:PackMeasurement};

// Only unconfirmed commands are reviewed again. Original receipts stay in the
// closed job and a new approval supplies new request identities.
export function remainingImportTable(job:CatalogueImportJob,variants:CatalogueVariant[]){
 if(!job.closed||variants.length!==job.commands.length-job.next)throw Error('job');
 const commands=job.commands.slice(job.next);
 if(commands.some((command,i)=>command.input.variantId!==variants[i]?.variantId))throw Error('variant');
 const table=offerTableFromRows([Array.from(importFields),...commands.map((command,i)=>{
  const x=command.input,m=x.measurement;
  return [variants[i]?.title??'',x.unit,String(x.priceMinor),x.currency,String(x.stockQty),
   String(x.available),variants[i]?.gtin??'',m?.kind??'',m?String(m.baseAmount):'',m?String(m.rateMinor):''];
 })]);
 const matches=Object.fromEntries(variants.map((variant,i)=>[i,variant])) as Record<number,CatalogueVariant>;
 return {table,matches};
}

export function editImportCell(table:ImportTable,row:number,field:ImportField,value:string):ImportTable{
 const column=table.mapping[field];
 if(!table.rows[row])return table;
 if(column<0){
  if(table.headers.length>=32)return table;
  return {headers:[...table.headers,field],mapping:{...table.mapping,[field]:table.headers.length},
   rows:table.rows.map((cells,i)=>[...cells,i===row?value:''])};
 }
 return {...table,rows:table.rows.map((cells,i)=>i===row?cells.map((cell,j)=>j===column?value:cell):cells)};
}
export function mapOfferRows(table:ImportTable,mapping:ImportMapping):ImportRow[]{
 const indices=importFields.map(k=>mapping[k]).filter(n=>n>=0);
 const validMapping=indices.length===new Set(indices).size&&importFields.slice(0,6).every(k=>mapping[k]>=0)&&indices.every(n=>n<table.headers.length);
 const codes=table.rows.map(c=>{const raw=(c[mapping.gtin]??'').trim();return raw?normalizeGTIN(raw):''});
 const counts=new Map<string,number>();
 for(const code of codes)if(code)counts.set(code,(counts.get(code)??0)+1);
 return table.rows.map((cells,i)=>{
  const read=(k:ImportField)=>(cells[mapping[k]]??'').trim();
  const title=read('title'),unit=read('unit'),currency=read('currency').toUpperCase();
  const priceMinor=parseIntegerInput(read('priceMinor'),1,Number.MAX_SAFE_INTEGER);
  const stockQty=parseIntegerInput(read('stockQty'),0,2147483647);
  const a=read('available').toLowerCase(),raw=read('gtin'),gtin=raw?normalizeGTIN(raw):'';
  const available=a==='true'||a==='1'||a==='نعم';
  const kind=read('packKind').toLowerCase(),sizeText=read('baseAmount'),rateText=read('rateMinor');
  let measurement:PackMeasurement|undefined,invalidPack=false;
  if(kind||sizeText||rateText){
   const packKind=kind==='mass'||kind==='volume'||kind==='length'?kind:null;
   const size=parseIntegerInput(sizeText,1,Number.MAX_SAFE_INTEGER);
   const rate=parseIntegerInput(rateText,1,Number.MAX_SAFE_INTEGER);
   if(!packKind||size===null||rate===null||stockQty===null||priceMinor===null)invalidPack=true;
   else {
    const total=BigInt(size)*BigInt(stockQty);
    const suffix=packKind==='mass'?'غ':packKind==='volume'?'مل':'مم';
    if(total>BigInt(Number.MAX_SAFE_INTEGER)||unit!==`عبوة ${size} ${suffix}`||
      measuredPriceMinor(rate,size)!==priceMinor)invalidPack=true;
    else measurement={kind:packKind,baseAmount:size,availableBase:Number(total),rateMinor:rate};
   }
  }
  const validText=(v:string,max:number)=>!!v&&Array.from(v).length<=max&&!/[\p{Cc}\uFFFD]/u.test(v);
  let error=!validMapping?'راجع مطابقة الأعمدة.':
   !validText(title,120)||!validText(unit,40)||priceMinor===null||stockQty===null||!/^[A-Z]{3}$/.test(currency)||
   !['true','false','1','0','نعم','لا'].includes(a)||gtin===null?'بيانات الصف غير صالحة.':'';
  if(!error&&invalidPack)error='تحقق من نوع القياس ومقدار العبوة وسعرها والكمية الكاملة.';
  if(validMapping&&gtin&&(counts.get(gtin)??0)>1)error='باركود مكرر في الملف.';
  return {line:i+2,title,unit,priceMinor:priceMinor??0,currency,stockQty:stockQty??0,available,gtin:gtin??'',error,...(measurement?{measurement}:{})};
 });
}

// Name results are suggestions only. A Merchant must explicitly choose a
// variant before it can enter an approved import command.
export async function suggestOfferMatches(
 rows:ImportRow[],matches:Record<number,CatalogueVariant>,
 search:(title:string)=>Promise<CatalogueVariant[]>,stopped:()=>boolean
):Promise<{suggestions:Record<number,CatalogueVariant[]>;failed:number}>{
 const suggestions:Record<number,CatalogueVariant[]>={};
 const titles=new Map<string,number[]>();
 rows.forEach((row,i)=>{
  if(row.error||row.gtin||matches[i]||!row.title)return;
  const indices=titles.get(row.title)??[];indices.push(i);titles.set(row.title,indices);
 });
 const queue=[...titles.entries()];let cursor=0,failed=0;
 const normalize=(s:string)=>Array.from(s.normalize('NFKC').toLowerCase().replace(/[أإآٱ]/g,'ا'))
  .filter(char=>{const code=char.codePointAt(0)??0;return code!==0x640&&!(code>=0x64b&&code<=0x652)&&code!==0x670})
  .join('').trim();
 async function worker(){
  while(!stopped()){
   const entry=queue[cursor++];if(!entry)return;
   const [title,indices]=entry;
   try{
    const variants=await search(title);
    const q=normalize(title);
    const score=(v:CatalogueVariant)=>normalize(v.title)===q?2:normalize(v.title).startsWith(q)?1:0;
    const ranked=[...variants].sort((a,b)=>score(b)-score(a)||a.variantId-b.variantId).slice(0,3);
    for(const i of indices)suggestions[i]=ranked;
   }catch{failed+=indices.length}
  }
 }
 await Promise.all(Array.from({length:Math.min(4,queue.length)},worker));
 return {suggestions,failed};
}

export function changesExistingOffer(row:ImportRow,item:CatalogItem){
 return row.unit!==item.unit||row.priceMinor!==item.priceMinor||row.currency!==item.currency||
  row.stockQty!==item.stockQty||row.available!==item.available;
}

export function canUpdateExistingOffer(row:ImportRow,item:CatalogItem){
 return !row.measurement&&row.unit===item.unit&&row.stockQty===item.stockQty&&
  (row.priceMinor!==item.priceMinor||row.currency!==item.currency||row.available!==item.available);
}

export function offerImportPreferences(preferences:CommandStorage,scope:string,storeId:number,environment=''){
 if(!/^[a-f0-9]{64}$/.test(scope)||!Number.isSafeInteger(storeId)||storeId<1)throw Error('scope');
 const key='bthwani.merchant.offer-import.v1.'+(environment?environment+'.':'')+scope+'.'+storeId+'.mapping';
 return {
  mapping:(headers:string[]):ImportMapping|null=>{
   const raw=preferences.read(key);if(!raw)return null;
   const saved=JSON.parse(raw) as {headers:string[];mapping:Partial<ImportMapping>};
   if(!saved||JSON.stringify(saved.headers)!==JSON.stringify(headers)||!saved.mapping)return null;
   const valid=importFields.every(k=>{const n=saved.mapping[k];return Number.isInteger(n)&&n!==undefined&&n>=-1&&n<headers.length});
   return valid?saved.mapping as ImportMapping:null;
  },
  saveMapping:(headers:string[],mapping:ImportMapping)=>{
   const value=JSON.stringify({headers,mapping});
   let bytes=0;for(const c of value){const n=c.codePointAt(0)??0;bytes+=n<128?1:n<2048?2:n<65536?3:4;}
   if(bytes>1800||headers.length>32||!importFields.every(k=>Number.isInteger(mapping[k])&&mapping[k]>=-1&&mapping[k]<headers.length))throw Error('storage');
   preferences.write(key,value);
  },
  clearMapping:()=>preferences.clear(key)
 };
}

export async function matchOfferBarcodes(
 rows:ImportRow[],existing:Record<number,CatalogueVariant>,
 lookup:(gtin:string)=>Promise<CatalogueVariant[]>,stopped:()=>boolean,
):Promise<{matches:Record<number,CatalogueVariant>;failed:number}>{
 const matches:Record<number,CatalogueVariant>={};
 const pending=rows.map((row,index)=>!row.error&&row.gtin&&!existing[index]?index:-1).filter(index=>index>=0);
 let cursor=0,failed=0;
 async function worker(){
  while(!stopped()){
   const index=pending[cursor++];
   if(index===undefined)return;
   const row=rows[index];
   if(!row)return;
   const code=row.gtin;
   try{
    const page=await lookup(code);
    if(stopped())return;
    const exact=page.find(variant=>variant.gtin===code);
    if(exact)matches[index]=exact;
   }catch{failed++}
  }
 }
 await Promise.all(Array.from({length:Math.min(4,pending.length)},worker));
 return {matches,failed};
}
