import {normalizeGTIN} from '@bthwani/api-client';

export type CatalogueImportRow={title:string;brand:string;label:string;gtin:string;category?:string};
export const CATALOGUE_IMPORT_LIMIT=1000;
export function parseCatalogueImport(text:string):CatalogueImportRow[]{
 if(text.length>524288)throw Error('الملف أكبر من الحد المسموح.');
 const input=text.replace(/^\uFEFF/,'');
 const rows:string[][]=[];let row:string[]=[],field='',quoted=false,closed=false;
 const finishField=()=>{row.push(field);field='';closed=false};
 const finishRow=()=>{finishField();rows.push(row);row=[];if(rows.length>2001)throw Error('الحد الأقصى 1000 صف.')};
 for(let i=0;i<input.length;i++){
  const c=input[i];
  if(quoted){if(c==='"'&&input[i+1]==='"'){field+='"';i++}else if(c==='"'){quoted=false;closed=true}else field+=c}
  else if(c===',')finishField();
  else if(c==='\n'||c==='\r'){if(c==='\r'&&input[i+1]==='\n')i++;finishRow()}
  else if(closed)throw Error('تنسيق CSV غير صالح.');
  else if(c==='"'&&field==='')quoted=true;
  else if(c==='"')throw Error('تنسيق CSV غير صالح.');
  else field+=c;
 }
 if(quoted)throw Error('تنسيق CSV غير صالح.');
 if(field||row.length||closed)finishRow();
 const header=rows.shift();
 const withCategory=header?.join(',')==='title,brand,label,gtin,category';
 if(!withCategory&&header?.join(',')!=='title,brand,label,gtin')throw Error('استخدم الأعمدة title,brand,label,gtin مع category اختياريًا.');
 const entries=rows.map((cells,index)=>({cells,line:index+2})).filter(({cells})=>!(cells.length===1&&cells[0]===''));
 if(!entries.length)throw Error('استخدم الأعمدة title,brand,label,gtin.');
 if(entries.length>CATALOGUE_IMPORT_LIMIT)throw Error('الحد الأقصى 1000 صف.');
 const identities=new Set<string>(),codes=new Set<string>();
 return entries.map(({cells,line})=>{
  const [title='',brand='',label='',raw='',category='']=cells;
  const valid=(s:string)=>s.trim()===s&&Array.from(s).length<=120&&!/[\p{Cc}\uFFFD]/u.test(s);
  const gtin=raw?normalizeGTIN(raw):'';
  const key=JSON.stringify([title.toLocaleLowerCase(),brand.toLocaleLowerCase(),label.toLocaleLowerCase()]);
  if(cells.length!==(withCategory?5:4)||!title||!label||!valid(title)||!valid(brand)||!valid(label)||
   category.trim()!==category||category.length>1000||/[\p{Cc}\uFFFD]/u.test(category)||
   Array.from(title).length+Array.from(label).length+3>120||gtin===null||identities.has(key)||(gtin&&codes.has(gtin)))
   throw Error('بيانات غير صالحة أو مكررة في الصف '+line+'.');
  identities.add(key);if(gtin)codes.add(gtin);
  return {title,brand,label,gtin,...(withCategory&&category?{category}: {})};
 });
}
