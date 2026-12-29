import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

registerHooks({
  resolve(specifier, context, next) {
    try {
      return next(specifier, context);
    } catch (error) {
      if (specifier.startsWith(".") && !/\.[a-z]+$/i.test(specifier))
        return next(specifier + ".ts", context);
      throw error;
    }
  },
});

const { canUpdateExistingOffer, offerImportPreferences, parseOfferCSV } =
  await import("./catalog-import.ts");

test("import updates commercial fields without changing stock or sale units", () => {
  const item = { unit: "قطعة", stockQty: 4, priceMinor: 100, currency: "YER", available: true };
  assert.equal(canUpdateExistingOffer({ ...item, priceMinor: 200 }, item), true);
  assert.equal(canUpdateExistingOffer({ ...item, available: false }, item), true);
  assert.equal(canUpdateExistingOffer(item, item), false);
  assert.equal(canUpdateExistingOffer({ ...item, priceMinor: 200, stockQty: 5 }, item), false);
  assert.equal(canUpdateExistingOffer({ ...item, priceMinor: 200, unit: "علبة" }, item), false);
  assert.equal(canUpdateExistingOffer({ ...item, priceMinor: 200, measurement: {} }, item), false);
});

test("column preferences are limited to the account and store", () => {
  const values = new Map();
  const storage = {
    read: key => values.get(key) ?? null,
    write: (key, value) => values.set(key, value),
    clear: key => values.delete(key),
  };
  const table = parseOfferCSV("title,unit,priceMinor,currency,stockQty,available\nTea,unit,100,YER,4,true");
  const preferences = offerImportPreferences(storage, "a".repeat(64), 1);
  preferences.saveMapping(table.headers, table.mapping);
  assert.deepEqual(preferences.mapping(table.headers), table.mapping);
  assert.equal(preferences.mapping(["different"]), null);
  assert.equal(offerImportPreferences(storage, "a".repeat(64), 2).mapping(table.headers), null);
  assert.equal(offerImportPreferences(storage, "b".repeat(64), 1).mapping(table.headers), null);
  preferences.clearMapping();
  assert.equal(preferences.mapping(table.headers), null);
});

test("CSV bounds, quoting, duplicate barcodes and correction preserve reviewed rows", async () => {
  const {mapOfferRows, editImportCell, workbookOfferTable} = await import("./catalog-import.ts");
  const table=parseOfferCSV('title,unit,priceMinor,currency,stockQty,available,gtin\r\n"Tea, green",unit,100,USD,4,true,\r\nCoffee,unit,0,USD,2,false,');
  assert.equal(mapOfferRows(table,table.mapping)[0].title,"Tea, green");
  assert.ok(mapOfferRows(table,table.mapping)[1].error);
  const fixed=editImportCell(table,1,"priceMinor","250");
  assert.equal(mapOfferRows(fixed,fixed.mapping)[1].error,"");
  assert.ok(mapOfferRows(table,table.mapping)[1].error);
  assert.throws(()=>parseOfferCSV("x".repeat(65537)));
  assert.throws(()=>parseOfferCSV("a,b\n"+Array(101).fill("x,y").join("\n")));
  assert.throws(()=>parseOfferCSV('a,b\n"bad,b'));
  assert.throws(()=>workbookOfferTable([["a","b"],["x","y","z"]]));
  const dup=parseOfferCSV("title,unit,priceMinor,currency,stockQty,available,gtin\nA,u,1,USD,1,true,4006381333931\nB,u,1,USD,1,true,4006381333931");
  assert.ok(mapOfferRows(dup,dup.mapping).every(row=>row.error));
});

test("closed import recovery excludes confirmed commands and checks exact variants", async()=>{
  const {remainingImportTable,mapOfferRows}=await import("./catalog-import.ts");
  const command=(variantId)=>({title:"Item",input:{variantId,requestId:"id",unit:"unit",priceMinor:200,currency:"USD",stockQty:4,available:true}});
  const job={closed:true,next:1,commands:[command(1),command(2)],receipts:[{index:0,itemId:1,revision:"1"}]};
  const variant={variantId:2,title:"Coffee",gtin:"",label:"Unit"};
  const result=remainingImportTable(job,[variant]);
  assert.equal(result.table.rows.length,1);
  assert.equal(result.matches[0].variantId,2);
  assert.equal(mapOfferRows(result.table,result.table.mapping)[0].priceMinor,200);
  assert.throws(()=>remainingImportTable(job,[{...variant,variantId:1}]));
  assert.throws(()=>remainingImportTable({...job,closed:false},[variant]));
});

test("barcode lookup only matches exact identities and reports failures",async()=>{
  const {matchOfferBarcodes}=await import("./catalog-import.ts");
  const rows=[
    {gtin:"123",error:""},{gtin:"456",error:""},{gtin:"789",error:""},
    {gtin:"bad",error:"invalid"},{gtin:"",error:""},
  ];
  const result=await matchOfferBarcodes(rows,{},async code=>{
    if(code==="789")throw Error("offline");
    return [{variantId:1,gtin:code==="123"?"123":"different"}];
  },()=>false);
  assert.equal(result.matches[0].variantId,1);
  assert.equal(result.matches[1],undefined);
  assert.equal(result.failed,1);
  assert.deepEqual(await matchOfferBarcodes(rows,{},async()=>{throw Error()},()=>true),{matches:{},failed:0});
});
