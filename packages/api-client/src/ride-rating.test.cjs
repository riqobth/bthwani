const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {productClient,ServiceError}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));

test('ride ratings validate inputs and durable owned receipts',async()=>{
 const client=productClient('http://127.0.0.1:1','http://127.0.0.1:1','browser');
 const session={mode:'browser'};
 const ride={id:7,customerPersonId:2,pickupAreaId:1,pickupAddress:'أ',dropoffAreaId:2,
  dropoffAddress:'ب',vehicleClass:'economy',status:'completed',fareMinor:1500,
  fareCurrency:'YER',fareApproved:true,revision:5,rating:4,
  createdAt:'2026-12-19T00:00:00Z',updatedAt:'2026-12-19T00:00:00Z'};
 const original=global.fetch;
 const rejected=status=>e=>e instanceof ServiceError&&e.status===status;
 try{
  let calls=0;
  global.fetch=async request=>{
   calls++;
   assert.equal(new URL(request.url).pathname,'/mobility/rides/7/rating');
   assert.deepEqual(await request.json(),{rating:4});
   return Response.json(ride);
  };
  assert.deepEqual(await client.rateCustomerRide(session,7,4),ride);
  for(const rating of [0,6,1.5,NaN])await assert.rejects(client.rateCustomerRide(session,7,rating),rejected(400));
  assert.equal(calls,1);
  for(const invalid of [{...ride,id:8},{...ride,rating:3},{...ride,status:'assigned'},{...ride,rating:6}]){
   global.fetch=async()=>Response.json(invalid);
   await assert.rejects(client.rateCustomerRide(session,7,4),rejected(503));
  }
  global.fetch=async()=>Response.json({}, {status:409});
  await assert.rejects(client.rateCustomerRide(session,7,4),rejected(409));
 }finally{global.fetch=original}
});
