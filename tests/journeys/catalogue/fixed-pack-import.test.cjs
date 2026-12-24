const {test}=require('node:test');
const assert=require('node:assert/strict');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
const {root}=require('./source-api.cjs');

test('measured catalogue imports accept only exact whole packs with canonical units',async()=>{
 const {mapOfferRows,parseOfferCSV}=await import(pathToFileURL(path.join(root,'apps/merchant/src/features/catalog/catalog-import.ts')).href);
 const header='title,unit,priceMinor,currency,stockQty,available,packKind,baseAmount,rateMinor\n';
 const suffixes={mass:'غ',volume:'مل',length:'مم'};
 for(const [kind,suffix] of Object.entries(suffixes)){
  for(const size of [1,125,250,333,500,1000,1500,9007199254740991]){
   for(const rate of [0,1,100,500,1000,1200,9007199254740991]){
    for(const count of [0,1,7,2147483647]){
     const product=BigInt(size)*BigInt(rate);
     const total=BigInt(size)*BigInt(count);
     const price=product/1000n;
     const valid=product%1000n===0n&&price<=9007199254740991n&&total<=9007199254740991n;
     const unit=`عبوة ${size} ${suffix}`;
     const row=price<=9007199254740991n?Number(price):0;
     const table=parseOfferCSV(header+`Item,${unit},${row},YER,${count},true,${kind},${size},${rate}`);
     const [result]=mapOfferRows(table,table.mapping);
     assert.equal(result.error==='',valid,`${kind}, ${size}, ${rate}, ${count}`);
     if(valid)assert.deepEqual(result.measurement,{kind,baseAmount:size,availableBase:Number(total),rateMinor:rate});
    }
   }
  }
 }
 const invalid=[
  'Item,عبوة 250 غ,300,YER,8,true,mass,250,',
  'Item,عبوة 250 غ,301,YER,8,true,mass,250,1200',
  'Item,عبوة 250 مل,300,YER,8,true,mass,250,1200',
  'Item,عبوة 250 غ,300,YER,8,true,unknown,250,1200',
  'Item,عبوة 250 غ,300,YER,2147483648,true,mass,250,1200',
  'Item,عبوة 0 غ,0,YER,0,true,mass,0,0'
 ];
 for(const text of invalid){
  const table=parseOfferCSV(header+text);
  assert.ok(mapOfferRows(table,table.mapping)[0].error,text);
 }
 const legacy=parseOfferCSV(header+'Item,عبوة 250 غ,300,YER,8,true,,,');
 assert.equal(mapOfferRows(legacy,legacy.mapping)[0].measurement,undefined);
});

test('import validation preserves mapping, availability and barcode boundaries',async()=>{
 const {mapOfferRows,parseOfferCSV}=await import(pathToFileURL(path.join(root,'apps/merchant/src/features/catalog/catalog-import.ts')).href);
 const table=parseOfferCSV('title,unit,priceMinor,currency,stockQty,available,gtin\nItem,each,10,YER,2,true,00000000000017');
 const original=table.rows[0];
 for(const [value,expected] of [['true',true],['1',true],['نعم',true],['false',false],['0',false],['لا',false]]){
  const row=[...original];row[5]=value;
  const [result]=mapOfferRows({...table,rows:[row]},table.mapping);
  assert.equal(result.error,'',value);assert.equal(result.available,expected,value);
 }
 for(const [column,value] of [[0,''],[0,'x'.repeat(121)],[0,'bad\u0001title'],[1,''],[1,'x'.repeat(41)],[1,'bad\u0001unit'],[5,'unknown']]){
  const row=[...original];row[column]=value;
  assert.ok(mapOfferRows({...table,rows:[row]},table.mapping)[0].error,`column ${column} ${value}`);
 }
 assert.equal(mapOfferRows(table,table.mapping)[0].error,'');
 const duplicated=mapOfferRows({...table,rows:[original,original]},table.mapping);
 assert.ok(duplicated.every(row=>row.error));
 for(const mapping of [
  {...table.mapping,unit:0},
  {...table.mapping,title:-1},
  {...table.mapping,unit:table.headers.length}
 ])assert.match(mapOfferRows(table,mapping)[0].error,/راجع مطابقة الأعمدة/);
});
