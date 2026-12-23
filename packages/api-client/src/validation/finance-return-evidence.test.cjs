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
