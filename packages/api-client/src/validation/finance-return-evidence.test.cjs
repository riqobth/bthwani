const {test}=require('node:test');
const assert=require('node:assert/strict');
const {parseReturnPaymentEvidence:parse,parseReturnEvidenceAttestation:attest}=require(require('node:path').join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/validation/finance.js'));
const v='a'.repeat(64);
const row={orderId:7,storeId:2,itemId:3,title:'قميص',unit:'قطعة',soldQuantity:2,returnedQuantity:1,condition:'damaged',
 inspectedAt:'2026-12-01T10:00:00Z',reason:'damaged_item',currency:'YER',orderTotalMinor:5000,lineTotalMinor:2500,
 paymentState:'held',holdEntryId:11,releaseEntryId:null,settlementEntryId:null};
const ok=p=>parse(p);
const bad=p=>assert.throws(()=>parse(p),e=>e.status===503,JSON.stringify(p).slice(0,200));
const page=(...items)=>({items,more:false});
test('accepts each consistent payment state',()=>{
 ok(page({...row,paymentState:'not_required',orderTotalMinor:0,lineTotalMinor:0,holdEntryId:null}));
 ok(page({...row,paymentState:'no_evidence',holdEntryId:null}));
 assert.equal(ok(page(row)).items[0].paymentState,'held');
 ok(page({...row,paymentState:'released',releaseEntryId:12}));
 ok(page({...row,paymentState:'settled',settlementEntryId:13}));
 ok(page({...row,paymentState:'evidence_conflict',holdEntryId:null,releaseEntryId:12}));
 ok(page({...row,attestation:{version:v,state:'pending',recordedAt:null}}));
 ok(page({...row,attestation:{version:v,state:'recorded',recordedAt:'2026-12-02T00:00:00Z'}}));
});
test('rejects state and evidence relationships the server cannot produce',()=>{
 bad(page({...row,paymentState:'held',holdEntryId:null}));
 bad(page({...row,paymentState:'released'}));
 bad(page({...row,paymentState:'settled',releaseEntryId:12,settlementEntryId:13}));
 bad(page({...row,paymentState:'not_required'}));
 bad(page({...row,paymentState:'no_evidence'}));
 bad(page({...row,paymentState:'released',releaseEntryId:11}));
 bad(page({...row,paymentState:'settled',settlementEntryId:11}));
 ok(page({...row,paymentState:'evidence_conflict',holdEntryId:null}));
 bad(page({...row,paymentState:'evidence_conflict',holdEntryId:11,releaseEntryId:11}));
});
test('rejects malformed fields, bounds, duplicates and paging',()=>{
 for(const r of [{...row,extra:1},{...row,orderId:0},{...row,returnedQuantity:3},{...row,lineTotalMinor:5001},
  {...row,currency:'yer'},{...row,inspectedAt:'x'},{...row,reason:'other'},{...row,condition:'new'},
  {...row,paymentState:'unknown'},{...row,holdEntryId:-1},{...row,title:''},{...row,returnedQuantity:0},
  {...row,attestation:{version:'x',state:'pending',recordedAt:null}},
  {...row,attestation:{version:v,state:'recorded',recordedAt:null}},
  {...row,attestation:{version:v,state:'pending',recordedAt:'2026-12-02T00:00:00Z'}}]) bad(page(r));
 bad(page(row,row));
 bad({items:[row],more:true});
 bad({items:Array(21).fill(0).map((_,i)=>({...row,itemId:i+1})),more:false});
 bad({items:[row]});
 assert.throws(()=>attest({version:v,state:'changed',recordedAt:null,x:1}));
});

const lines=[
 {itemId:3,title:row.title,unit:row.unit,unitPriceMinor:2500,quantity:2,lineTotalMinor:5000},
 {itemId:4,title:'Other',unit:'piece',unitPriceMinor:1000,quantity:1,lineTotalMinor:1000},
];
const coupon={orderId:7,storeId:2,couponId:9,code:'SAVE10',title:'Merchant offer',fundingSource:'merchant',
 currency:'YER',discountType:'percent_bps',discountValue:1000,subtotalMinor:6000,discountMinor:600,finalTotalMinor:5400,
 lineCount:2,lines,redeemedAt:'2026-12-01T09:00:00Z'};
const couponRow={...row,orderTotalMinor:5400,lineTotalMinor:5000,coupon};
const enriched=(...items)=>({items,more:false,couponEvidenceIncluded:true});
test('validates captured coupon arithmetic and every exact line before accepting gross amounts',()=>{
 assert.equal(parse(enriched(couponRow),true).items[0].coupon.discountMinor,600);
 const large={...coupon,discountValue:9000,discountMinor:5400,finalTotalMinor:600};
 const discounted={...couponRow,orderTotalMinor:600,coupon:large};
 assert.equal(parse(enriched(discounted),true).items[0].lineTotalMinor,5000);
 const zero={...coupon,discountValue:1,discountMinor:0,finalTotalMinor:6000};
 assert.equal(parse(enriched({...couponRow,orderTotalMinor:6000,coupon:zero}),true).items[0].coupon.discountMinor,0);
 const free={...coupon,discountValue:10000,discountMinor:6000,finalTotalMinor:0};
 parse(enriched({...couponRow,orderTotalMinor:0,coupon:free,paymentState:'not_required',holdEntryId:null}),true);
 const fixed={...coupon,discountType:'fixed_minor',discountValue:7000,discountMinor:6000,finalTotalMinor:0};
 parse(enriched({...couponRow,orderTotalMinor:0,coupon:fixed,paymentState:'not_required',holdEntryId:null}),true);
});
test('rejects conflicting, unbound, old and malformed coupon projections',()=>{
 assert.throws(()=>parse(page(row),true),e=>e.status===503);
 bad(page(couponRow));
 for(const badCoupon of [
  {...coupon,orderId:8},{...coupon,storeId:4},{...coupon,couponId:0},{...coupon,code:'save'},
  {...coupon,fundingSource:'platform'},{...coupon,currency:'USD'},{...coupon,discountType:'other'},
  {...coupon,discountValue:10001},{...coupon,discountMinor:601},{...coupon,subtotalMinor:5999},
  {...coupon,finalTotalMinor:5399},{...coupon,lineCount:1},{...coupon,lines:[lines[1],lines[0]]},
  {...coupon,lines:[lines[0],lines[0]]},{...coupon,lines:[{...lines[0],quantity:1},lines[1]]},
  {...coupon,lines:[{...lines[0],title:'Different'},lines[1]]},
  {...coupon,lines:[{...lines[0],itemId:8},lines[1]]},
  {...coupon,redeemedAt:'bad'},{...coupon,title:''},{...coupon,extra:true},
 ])bad(enriched({...couponRow,coupon:badCoupon}));
 bad({...enriched(couponRow),couponEvidenceIncluded:false});
 bad(enriched({...couponRow,coupon:null}));
 bad(enriched({...couponRow,coupon:undefined}));
});

test('requires exact full physical and price evidence for measured returns',()=>{
 const measuredQuantity={kind:'mass',baseUnit:'غ',requestedBase:400,basisBase:1000,rateMinor:1250,
  currency:'YER',offerRevision:'9',amountMinor:500};
 const measured={...row,soldQuantity:1,returnedQuantity:1,orderTotalMinor:500,lineTotalMinor:500,measuredQuantity};
 assert.deepEqual(parse(enriched(measured),true).items[0].measuredQuantity,measuredQuantity);
 for(const wrong of [{...measured,soldQuantity:2},{...measured,returnedQuantity:2},
  {...measured,orderTotalMinor:501},{...measured,lineTotalMinor:499},{...measured,currency:'USD'},
  {...measured,measuredQuantity:null},{...measured,measuredQuantity:{...measuredQuantity,amountMinor:501}},
  {...measured,measuredQuantity:{...measuredQuantity,baseUnit:'مل'}},
  {...measured,measuredQuantity:{...measuredQuantity,extra:true}},{...measured,coupon}])bad(enriched(wrong));
});
