import type {CatalogItem} from '@bthwani/api-client';
import {parseCatalogDocument} from './catalog-document';

type ExportItem=Pick<CatalogItem,'title'|'unit'|'priceMinor'|'currency'|'stockQty'|'available'>;
const header='title,unit,priceMinor,currency,stockQty,available';
const quote=(value:string)=>'"'+value.replace(/"/g,'""')+'"';
// Spreadsheet programs can interpret quoted cells as formulas. Reject dangerous
// prefixes instead of silently changing product data during a round trip.
function safeText(value:string){
 return typeof value==='string'&&!/^[\s\p{Cf}']*[=+\-@＝＋－＠]/u.test(value)&&
  // biome-ignore lint/suspicious/noControlCharactersInRegex: Reject control characters in exported cells.
  !/[\x00-\x1f\x7f-\x9f\uFFFD]/.test(value);
}
export function catalogExportChunks(items:readonly ExportItem[],gtins?:readonly string[]):string[]{
 if(gtins&&(gtins.length!==items.length||Array.from(gtins).some(code=>code!==''&&!/^[0-9]{14}$/.test(code))))throw Error('barcode');
 const chunks:string[]=[];
 for(let offset=0;offset<items.length;offset+=80){
  const rows=items.slice(offset,offset+80);
  if(rows.some(row=>!safeText(row.title)||!safeText(row.unit)||!/^[A-Z]{3}$/.test(row.currency)||
   typeof row.available!=='boolean'||!Number.isSafeInteger(row.priceMinor)||row.priceMinor<0||
   !Number.isInteger(row.stockQty)||row.stockQty<0||row.stockQty>2147483647))throw Error('invalid');
  const csv='\uFEFF'+header+(gtins?',gtin':'')+'\r\n'+rows.map((row,index)=>[
   quote(row.title),quote(row.unit),row.priceMinor,row.currency,row.stockQty,String(row.available),
   ...(gtins?[gtins[offset+index]??'']:[])
  ].join(',')).join('\r\n')+'\r\n';
  // The importer owns the file size and field bounds. Refuse an unsupported
  // snapshot rather than exporting a file the application cannot read.
  if(utf8Length(csv)>65536)throw Error('size');
  parseCatalogDocument(csv);
  chunks.push(csv);
 }
 return chunks;
}
function utf8Length(text:string){
 let size=0;
 for(const c of text){const n=c.codePointAt(0)!;size+=n<0x80?1:n<0x800?2:n<0x10000?3:4;}
 return size;
}
