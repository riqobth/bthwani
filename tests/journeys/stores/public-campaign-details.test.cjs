const {test}=require('node:test');
const assert=require('node:assert/strict');
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);throw error}
}});
test('public campaigns validate terms, identity, eligibility failures and page cursors',async()=>{
 const file=path.resolve(__dirname,'../../../packages/api-client/src/operations/marketing.ts');
 const {marketingOperations}=await import(pathToFileURL(file).href);
 const detail={id:30,storeId:4,storeName:'متجر',title:'عرض',code:'SAVE10',discountType:'percent_bps',
  discountValue:1000,currency:null,minSubtotalMinor:0,startsAt:'2026-01-01T00:00:00Z',endsAt:'2027-01-01T00:00:00Z'};
 let data=detail,status=200;
 const calls=[];
 const api={GET:async(...args)=>{calls.push(args);return {response:{ok:status===200,status},data}}};
 const ops=marketingOperations({api,bounded:fn=>fn(new AbortController().signal)});
 assert.deepEqual(await ops.publicCampaignDetail(4,30,true),detail);
 assert.deepEqual(calls.at(-1)[1].params,{path:{id:4,campaignId:30},query:{marketplace:true}});
 assert.deepEqual(await ops.publicCampaignDetail(4,30,false),detail);
 assert.equal(calls.at(-1)[1].params.query.marketplace,false);
 for(const patch of [{id:31},{storeId:5},{discountValue:10001},{currency:'YER'},
  {discountType:'fixed_minor',currency:null},{minSubtotalMinor:-1},{endsAt:detail.startsAt},{extra:true}]){
  data={...detail,...patch};
  await assert.rejects(ops.publicCampaignDetail(4,30,true),e=>e.status===503);
 }
 data={...detail,discountType:'fixed_minor',currency:'YER'};
 assert.deepEqual(await ops.publicCampaignDetail(4,30,false),data);
 status=404;await assert.rejects(ops.publicCampaignDetail(4,30,true),e=>e.status===404);status=200;
 const count=calls.length;
 await assert.rejects(ops.publicCampaignDetail(0,30,true),e=>e.status===400);
 await assert.rejects(ops.publicCampaignPage(0),e=>e.status===400);
 assert.equal(calls.length,count);
 const items=Array.from({length:24},(_,i)=>({...detail,id:30-i}));
 data={items,nextBefore:7};
 assert.deepEqual(await ops.publicCampaignPage(31),data);
 assert.equal(calls.at(-1)[1].params.query.before,31);
 for(const page of [{items,nextBefore:8},{items:[items[1],items[0]],nextBefore:null},
  {items:[],nextBefore:1}]){
  data=page;await assert.rejects(ops.publicCampaignPage(31),e=>e.status===503);
 }
 data={items:[detail],nextBefore:null};await assert.rejects(ops.publicCampaignPage(30),e=>e.status===503);
 data={items:[],nextBefore:null};assert.deepEqual(await ops.publicCampaignPage(7),data);
});
