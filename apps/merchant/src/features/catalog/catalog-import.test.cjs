const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {changesExistingOffer,suggestOfferMatches,matchOfferBarcodes,workbookOfferTable,parseOfferCSV,mapOfferRows,offerImportStore,executeOfferImport}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/catalog/catalog-import.js'));
const csv='title,unit,priceMinor,currency,stockQty,available,gtin\r\n"خبز، ""طازج""",حبة,0,YER,٢,true,00000000000017\r\n';
const scope='a'.repeat(64);
const input=n=>({requestId:'00000000-0000-4000-8000-00000000000'+n,variantId:n,unit:'حبة',priceMinor:20,currency:'YER',stockQty:2,available:true});
function storage(){
 const data=new Map();
 return {read:k=>data.get(k)??null,write:(k,v)=>{data.set(k,v)},clear:k=>{data.delete(k)}};
}
test('CSV recognizes headings, quotes, Arabic digits and leading zeros',()=>{
 const t=parseOfferCSV('\uFEFF'+csv),[r]=mapOfferRows(t,t.mapping);
 assert.deepEqual(r,{line:2,title:'خبز، "طازج"',unit:'حبة',priceMinor:0,currency:'YER',stockQty:2,available:true,gtin:'00000000000017',error:''});
 const reordered=parseOfferCSV('stock,unit,name,priceMinor,currency,available\n3,each,Bread,5,yer,0');
 assert.equal(mapOfferRows(reordered,reordered.mapping)[0].currency,'YER');
});
test('invalid CSV, duplicated columns, invalid values and duplicate codes are rejected',()=>{
 for(const s of ['a,a\n1,2','a,b\n"bad,2','a,b\n1','a\n'+'x'.repeat(65536),'a\n'+Array(102).fill('x').join('\n')])assert.throws(()=>parseOfferCSV(s));
 const t=parseOfferCSV(csv+csv.split('\r\n')[1]+'\r\n');
 assert.match(mapOfferRows(t,t.mapping)[1].error,/مكرر/);
 const m={...t.mapping,unit:t.mapping.title};
 assert.match(mapOfferRows(t,m)[0].error,/الأعمدة/);
 const bad=parseOfferCSV('title,unit,priceMinor,currency,stockQty,available,gtin\nA,each,-1,YER,0,true,123');
 assert.ok(mapOfferRows(bad,bad.mapping)[0].error);
});
test('mapping and commands are scoped; unknown replays the same command after reload',async()=>{
 const s=storage(),a=offerImportStore(s,scope,1),other=offerImportStore(s,scope,2);
 const t=parseOfferCSV(csv);a.saveMapping(t.headers,t.mapping);
 assert.deepEqual(a.mapping(t.headers),t.mapping);assert.equal(a.mapping(['other']),null);
 a.begin([1,2,3].map(n=>({title:'item '+n,input:input(n)})));
 assert.equal(other.progress(),null);
 const calls=[],done=[];
 const send=async c=>{calls.push(c.requestId);if(c.variantId===2&&calls.length===2)throw Error('lost')};
 assert.equal(await executeOfferImport(a,send,()=>false,p=>done.push(p.next),()=>false),'unknown');
 assert.deepEqual(done,[1]);
 const restored=offerImportStore(s,scope,1);
 assert.equal(await executeOfferImport(restored,send,()=>false,p=>done.push(p.next),()=>false),'complete');
 assert.deepEqual(calls,[1,2,2,3].map(n=>input(n).requestId));
 assert.deepEqual(done,[1,2,3]);restored.finish();assert.equal(a.progress(),null);
});
test('rejection stops later writes and interrupted persistence safely replays',async()=>{
 const s=storage(),a=offerImportStore(s,scope,1);
 a.begin([1,2].map(n=>({title:'item '+n,input:input(n)})));
 let calls=0;
 assert.equal(await executeOfferImport(a,async()=>{calls++;throw Error('conflict')},()=>false,()=>{},()=>true),'rejected');
 assert.equal(calls,1);assert.equal(a.progress().next,0);
 const advance=a.advance;a.advance=()=>{throw Error('disk')};
 await assert.rejects(executeOfferImport(a,async()=>{calls++},()=>false,()=>{},()=>false));
 a.advance=advance;assert.equal(a.command(0).input.requestId,input(1).requestId);
 assert.equal(await executeOfferImport(a,async()=>{calls++},()=>true,()=>{},()=>false),'stopped');
 assert.equal(calls,2);
});

test('existing offers require a change before they can be selected for update',()=>{
 const table=parseOfferCSV(csv),row=mapOfferRows(table,table.mapping)[0];
 const item={unit:row.unit,priceMinor:row.priceMinor,currency:row.currency,stockQty:row.stockQty,available:row.available};
 assert.equal(changesExistingOffer(row,item),false);
 for(const patch of [{unit:'عبوة'},{priceMinor:1},{currency:'USD'},{stockQty:3},{available:false}]){
  assert.equal(changesExistingOffer(row,{...item,...patch}),true);
 }
});

test('workbook rows share mapping and preserve text and missing trailing cells',()=>{
 const t=workbookOfferTable([['title','unit','priceMinor','currency','stockQty','available','gtin'],
  ['Bread','each','10','YER','2','true','00000000000017'],['Salt','each','0','YER','0','false']]);
 assert.equal(mapOfferRows(t,t.mapping)[0].gtin,'00000000000017');
 assert.equal(mapOfferRows(t,t.mapping)[1].error,'');
 assert.throws(()=>workbookOfferTable([['a'],['a','b']]));
});
test('mapping persists across tabs and is isolated by account, Store and environment',()=>{
 const tab=storage(),durable=storage(),otherTab=storage(),t=parseOfferCSV(csv);
 const a=offerImportStore(tab,scope,1,'',durable);
 const custom={...t.mapping,priceMinor:3,currency:2};
 a.saveMapping(t.headers,custom);
 const reopened=offerImportStore(otherTab,scope,1,'',durable);
 assert.deepEqual(reopened.mapping(t.headers),custom);
 assert.equal(reopened.mapping([...t.headers].reverse()),null);
 assert.equal(offerImportStore(otherTab,'b'.repeat(64),1,'',durable).mapping(t.headers),null);
 assert.equal(offerImportStore(otherTab,scope,2,'',durable).mapping(t.headers),null);
 assert.equal(offerImportStore(otherTab,scope,1,'different',durable).mapping(t.headers),null);
 reopened.clearMapping();
 assert.equal(a.mapping(t.headers),null);
});
test('legacy tab mapping migrates only after persistent storage succeeds',()=>{
 const tab=storage(),durable=storage(),t=parseOfferCSV(csv);
 offerImportStore(tab,scope,1).saveMapping(t.headers,t.mapping);
 const failing={...durable,write:()=>{throw Error('blocked')}};
 const a=offerImportStore(tab,scope,1,'',failing);
 assert.deepEqual(a.mapping(t.headers),t.mapping);
 assert.deepEqual(offerImportStore(tab,scope,1).mapping(t.headers),t.mapping);
 assert.throws(()=>a.saveMapping(t.headers,t.mapping));
 const b=offerImportStore(tab,scope,1,'',durable);
 assert.deepEqual(b.mapping(t.headers),t.mapping);
 assert.equal(offerImportStore(tab,scope,1).mapping(t.headers),null);
 assert.deepEqual(offerImportStore(storage(),scope,1,'',durable).mapping(t.headers),t.mapping);
 assert.throws(()=>b.saveMapping(['x'.repeat(2000)],t.mapping));
});

test('name suggestions are bounded, deduplicated and never select matches',async()=>{
 const t=parseOfferCSV('title,unit,priceMinor,currency,stockQty,available,gtin\n'+
  'أرز,حبة,10,YER,1,true,\nأرز,حبة,20,YER,1,true,\nسكر,حبة,10,YER,1,true,\nخبز,حبة,10,YER,1,true,\n');
 const rows=mapOfferRows(t,t.mapping),calls=[];
 const result=await suggestOfferMatches(rows,{},async title=>{
  calls.push(title);
  if(title==='سكر')throw Error('offline');
  return [4,3,2,1].map(variantId=>({variantId,title}));
 },()=>false);
 assert.deepEqual(calls.sort(),['أرز','سكر','خبز'].sort());
 assert.equal(result.failed,1);
 assert.deepEqual(result.suggestions[0].map(v=>v.variantId),[1,2,3]);
 assert.deepEqual(result.suggestions[1],result.suggestions[0]);
 assert.equal(result.suggestions[2],undefined);
 assert.deepEqual((await suggestOfferMatches(rows,{},async()=>{throw Error('unexpected')},()=>true)).suggestions,{});
});

test('barcode matching bounds reads, preserves partial results and stops on leaving',async()=>{
 const t=parseOfferCSV('title,unit,priceMinor,currency,stockQty,available,gtin\n'+
  Array.from({length:8},(_,i)=>'Item '+i+',each,10,YER,1,true,').join('\n'));
 const rows=mapOfferRows(t,t.mapping).map((row,i)=>({...row,gtin:'code'+i}));
 let active=0,peak=0;
 const result=await matchOfferBarcodes(rows,{},async code=>{
  active++;peak=Math.max(peak,active);
  await new Promise(resolve=>setTimeout(resolve,5));active--;
  if(code==='code2')throw Error('offline');
  return [{variantId:1,gtin:'wrong'},{variantId:2,gtin:code}];
 },()=>false);
 assert.equal(peak,4);assert.equal(result.failed,1);
 assert.equal(result.matches[2],undefined);assert.equal(result.matches[4].gtin,'code4');
 let stopped=false,calls=0;
 const cancelled=await matchOfferBarcodes(rows,{},async code=>{
  calls++;stopped=true;return [{variantId:2,gtin:code}];
 },()=>stopped);
 assert.equal(calls,1);assert.deepEqual(cancelled.matches,{});
});
