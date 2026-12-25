const {test}=require('node:test');
const assert=require('node:assert/strict');
const {parseOperatorExpiredOfferAttention:parse}=require(require('node:path').join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/validation/operator-expired-offer-attention.js'));
const item={id:9,storeId:2,storeName:'متجر',createdAt:'2026-12-24T12:00:00.000001Z'};
const page={asOf:'2026-12-25T12:00:00Z',items:[item,{...item,id:3,createdAt:'2026-12-24T12:00:00.000002Z'}],more:false};

test('attention preserves timestamp precision and rejects invalid or private data',()=>{
 assert.deepEqual(parse(page),page);
 for(const bad of [null,{}, {...page,more:true},{...page,asOf:'invalid'},{...page,items:null},
  {...page,items:[item,item]},{...page,items:[...page.items].reverse()},
  {...page,items:[{...item,id:0}]},{...page,items:[{...item,storeId:0}]},
  {...page,items:[{...item,storeName:''}]},{...page,items:[{...item,customer:'private'}]},
  {...page,items:[{...item,createdAt:'yesterday'}]},{...page,items:Array(6).fill(item)}])
  assert.throws(()=>parse(bad),e=>e.status===503);
 const sameTime={...page,items:[item,{...item,id:3}]};
 assert.throws(()=>parse(sameTime),e=>e.status===503);
 assert.equal(parse({...page,items:[]}).items.length,0);
 assert.equal(parse({...page,items:Array.from({length:5},(_,i)=>({...item,id:i+1})),more:true}).more,true);
});
