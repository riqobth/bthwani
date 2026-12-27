import { measuredPriceMinor, normalizeGTIN, parseIntegerInput, validSharedCatalogueOffer, type CatalogItem, type SharedCatalogueVariant, type SharedCatalogueOfferInput } from '@bthwani/api-client';
import type { CommandStorage } from '../command-slot';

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

type PackMeasurement=NonNullable<SharedCatalogueOfferInput['measurement']>;
export type ImportRow={line:number;title:string;unit:string;priceMinor:number;currency:string;stockQty:number;available:boolean;gtin:string;error:string;measurement?:PackMeasurement};
export function mapOfferRows(table:ImportTable,mapping:ImportMapping):ImportRow[]{
 const indices=importFields.map(k=>mapping[k]).filter(n=>n>=0);
 const validMapping=indices.length===new Set(indices).size&&importFields.slice(0,6).every(k=>mapping[k]>=0)&&indices.every(n=>n<table.headers.length);
 const codes=table.rows.map(c=>{const raw=(c[mapping.gtin]??'').trim();return raw?normalizeGTIN(raw):''});
 const counts=new Map<string,number>();
 for(const code of codes)if(code)counts.set(code,(counts.get(code)??0)+1);
 return table.rows.map((cells,i)=>{
  const read=(k:ImportField)=>(cells[mapping[k]]??'').trim();
  const title=read('title'),unit=read('unit'),currency=read('currency').toUpperCase();
  const priceMinor=parseIntegerInput(read('priceMinor'),0,Number.MAX_SAFE_INTEGER);
  const stockQty=parseIntegerInput(read('stockQty'),0,2147483647);
  const a=read('available').toLowerCase(),raw=read('gtin'),gtin=raw?normalizeGTIN(raw):'';
  const available=a==='true'||a==='1'||a==='نعم';
  const kind=read('packKind').toLowerCase(),sizeText=read('baseAmount'),rateText=read('rateMinor');
  let measurement:PackMeasurement|undefined,invalidPack=false;
  if(kind||sizeText||rateText){
   const packKind=kind==='mass'||kind==='volume'||kind==='length'?kind:null;
   const size=parseIntegerInput(sizeText,1,Number.MAX_SAFE_INTEGER);
   const rate=parseIntegerInput(rateText,0,Number.MAX_SAFE_INTEGER);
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
 rows:ImportRow[],matches:Record<number,SharedCatalogueVariant>,
 search:(title:string)=>Promise<SharedCatalogueVariant[]>,stopped:()=>boolean
):Promise<{suggestions:Record<number,SharedCatalogueVariant[]>;failed:number}>{
 const suggestions:Record<number,SharedCatalogueVariant[]>={};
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
    const score=(v:SharedCatalogueVariant)=>normalize(v.title)===q?2:normalize(v.title).startsWith(q)?1:0;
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

export type ImportCommand={title:string;input:SharedCatalogueOfferInput};
export type ImportProgress={count:number;next:number};
export function offerImportStore(storage:CommandStorage,scope:string,storeId:number,environment='',preferences:CommandStorage=storage){
 if(!/^[a-f0-9]{64}$/.test(scope)||!Number.isSafeInteger(storeId)||storeId<1)throw Error('scope');
 const key='bthwani.merchant.offer-import.v1.'+(environment?environment+'.':'')+scope+'.'+storeId;
 function progress():ImportProgress|null{
  const raw=storage.read(key);if(!raw)return null;
  const p=JSON.parse(raw) as ImportProgress;
  if(!p||!Number.isInteger(p.count)||p.count<1||p.count>100||!Number.isInteger(p.next)||p.next<0||p.next>p.count)throw Error('storage');
  return p;
 }
 function command(i:number):ImportCommand{
  const raw=storage.read(key+'.'+i);if(!raw)throw Error('storage');
  const c=JSON.parse(raw) as ImportCommand;
  if(!c||typeof c.title!=='string'||!validSharedCatalogueOffer(c.input))throw Error('storage');
  return c;
 }
 return {
  progress,command,
  mapping:(headers:string[]):ImportMapping|null=>{
   const prefKey=key+'.mapping';
   let raw=preferences.read(prefKey);
   let legacy=false;
   if(!raw&&preferences!==storage){raw=storage.read(prefKey);legacy=!!raw}
   if(!raw)return null;
   const saved=JSON.parse(raw) as {headers:string[];mapping:Partial<ImportMapping>};
   if(saved?.mapping)for(const field of importFields)if(saved.mapping[field]===undefined)saved.mapping[field]=-1;
   const valid=saved&&JSON.stringify(saved.headers)===JSON.stringify(headers)&&saved.mapping&&
    importFields.every(k=>{const n=saved.mapping[k];return Number.isInteger(n)&&n!==undefined&&n>=-1&&n<headers.length});
   if(!valid)return null;
   if(legacy){
    try{preferences.write(prefKey,raw);storage.clear(prefKey)}catch{}
   }
   return saved.mapping as ImportMapping;
  },
  saveMapping:(headers:string[],mapping:ImportMapping)=>{
   const value=JSON.stringify({headers,mapping});
   // Keep native secure-store values small, including multibyte headings.
   let bytes=0;for(const c of value){const n=c.codePointAt(0)??0;bytes+=n<128?1:n<2048?2:n<65536?3:4;}
   if(bytes>1800||headers.length>32||!importFields.every(k=>Number.isInteger(mapping[k])&&mapping[k]>=-1&&mapping[k]<headers.length))throw Error('storage');
   preferences.write(key+'.mapping',value);
   if(preferences!==storage){try{storage.clear(key+'.mapping')}catch{}}
  },
  clearMapping:()=>{
   preferences.clear(key+'.mapping');
   if(preferences!==storage)storage.clear(key+'.mapping');
  },
  begin:(commands:ImportCommand[])=>{
   if(progress()||!commands.length||commands.length>100||commands.some(c=>!validSharedCatalogueOffer(c.input))||
    new Set(commands.map(c=>c.input.variantId)).size!==commands.length||new Set(commands.map(c=>c.input.requestId)).size!==commands.length)throw Error('storage');
   commands.forEach((c,i)=>{storage.write(key+'.'+i,JSON.stringify(c))});
   storage.write(key,JSON.stringify({count:commands.length,next:0}));
  },
  advance:(expected:number)=>{
   const p=progress();if(!p||p.next!==expected||p.next>=p.count)throw Error('storage');
   storage.write(key,JSON.stringify({...p,next:p.next+1}));
  },
  finish:()=>{
   const p=progress();if(!p)return;
   // Clear the manifest first. Orphaned rows cannot be executed.
   storage.clear(key);
   for(let i=0;i<p.count;i++)storage.clear(key+'.'+i);
  }
 };
}

export async function executeOfferImport(
 store:ReturnType<typeof offerImportStore>,
 send:(input:SharedCatalogueOfferInput)=>Promise<unknown>,
 stopped:()=>boolean,
 changed:(p:ImportProgress)=>void,
 rejected:(e:unknown)=>boolean
):Promise<'complete'|'stopped'|'rejected'|'unknown'>{
 let p=store.progress();if(!p)throw Error('storage');
 while(p.next<p.count&&!stopped()){
  const command=store.command(p.next);
  try{await send(command.input)}catch(e){return rejected(e)?'rejected':'unknown'}
  // If persistence fails, replay the same immutable command on the next run.
  store.advance(p.next);const nextProgress=store.progress();if(!nextProgress)return 'stopped';p=nextProgress;
  changed(p);
 }
 return p.next===p.count?'complete':'stopped';
}

export async function matchOfferBarcodes(
 rows:ImportRow[],existing:Record<number,SharedCatalogueVariant>,
 lookup:(gtin:string)=>Promise<SharedCatalogueVariant[]>,stopped:()=>boolean,
):Promise<{matches:Record<number,SharedCatalogueVariant>;failed:number}>{
 const matches:Record<number,SharedCatalogueVariant>={};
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
