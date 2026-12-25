const {test}=require('node:test');
const assert=require('node:assert/strict');
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');

registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});

test('campaign reports distinguish links, coupons and private platform revenue',async()=>{
 const file=path.resolve(__dirname,'../../../packages/api-client/src/operations/marketing.ts');
 const {marketingOperations}=await import(pathToFileURL(file).href);
 const row={campaignId:4,currency:'YER',completedOrders:2,salesMinor:800,discountMinor:200,
  settledOrders:1,settledMinor:400,refundedOrders:1,refundMinor:100,linkedOrders:3,
  returningCustomers:1,platformRevenueMinor:null};
 const report={from:'2026-12-20T00:00:00Z',until:'2026-12-27T00:00:00Z',days:7,rows:[row]};
 let data=report,status=200;
 const calls=[];
 const api={GET:async(...args)=>{calls.push(args);return {response:{ok:status===200,status},data}}};
 const ops=marketingOperations({api,headers:()=>({}),bounded:fn=>fn(new AbortController().signal)});
 assert.deepEqual(await ops.storeMarketingResults({},7,7),report);
 assert.equal(calls.at(-1)[0],'/stores/{id}/marketing/results');
 data={...report,rows:[{...row,completedOrders:0,salesMinor:0,discountMinor:0,settledOrders:0,
  settledMinor:0,refundedOrders:0,refundMinor:0,returningCustomers:0}]};
 assert.deepEqual(await ops.storeMarketingResults({},7,7),data);
 for(const patch of [{linkedOrders:-1},{returningCustomers:3},{platformRevenueMinor:1},
  {settledOrders:3},{settledMinor:801},{refundMinor:401},{refundedOrders:0}]){
  data={...report,rows:[{...row,...patch}]};
  await assert.rejects(ops.storeMarketingResults({},7,7),error=>error.status===503);
 }
 data={...report,rows:[{...row,platformRevenueMinor:15}]};
 assert.deepEqual(await ops.operatorMarketingResults({},7),data);
 assert.equal(calls.at(-1)[0],'/operator/marketing/results');
 for(const value of [null,-1,401]){
  data={...report,rows:[{...row,platformRevenueMinor:value}]};
  await assert.rejects(ops.operatorMarketingResults({},7),error=>error.status===503);
 }
 data=report;
 await assert.rejects(ops.storeMarketingResults({},7,30),error=>error.status===503);
 for(const malformed of [null,{...report,days:30},{...report,from:'invalid'},
  {...report,until:'invalid'},{...report,until:'2026-12-28T00:00:00Z'},{...report,rows:null},
  {...report,from:1,until:'2001-01-08T00:00:00Z'},
  {...report,from:'2001-01-25T00:00:00Z',until:2}]){
  data=malformed;
  await assert.rejects(ops.storeMarketingResults({},7,7),error=>error.status===503);
 }
 const count=calls.length;
 await assert.rejects(ops.storeMarketingResults({},0,7),error=>error.status===400);
 await assert.rejects(ops.storeMarketingResults({},7,14),error=>error.status===400);
 assert.equal(calls.length,count);
 data={};
 await assert.rejects(ops.operatorCampaigns({}),error=>error.status===503);
 data=[];
 assert.deepEqual(await ops.operatorCampaigns({}),[]);
 status=403;
 await assert.rejects(ops.operatorMarketingResults({},7),error=>error.status===403);
});
