import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {parseProductReportSnapshot,parseProductReportPage,parseProductReportPreparation}=await import('./product-report-contract.ts');
const {productReportOperations}=await import('./product-reports.ts');
const {supportOperations}=await import('../support/support.ts');
const snapshot={offerId:12,storeId:2,productId:3,variantId:4,productRevision:1,offerRevision:2,scopeStoreId:null,title:'Item',label:'Unit',unit:'piece'};
const version='a'.repeat(64),date='2026-01-01T00:00:00Z',key='11111111-1111-4111-8111-111111111111';
const entry={caseId:9,report:snapshot,body:'Wrong unit',createdAt:date,current:snapshot,version,review:null};
const supportCase={id:9,orderId:null,productReport:snapshot,subject:'بلاغ عن بيانات المنتج',state:'open',createdAt:date,latestMessageId:10,resolution:null};
test('validates report identity, scoped snapshots and cursor ordering',()=>{
 assert.deepEqual(parseProductReportSnapshot(snapshot),snapshot);
 assert.throws(()=>parseProductReportSnapshot({...snapshot,scopeStoreId:8}));
 assert.throws(()=>parseProductReportPreparation({report:snapshot,version:'invalid'}));
 assert.deepEqual(parseProductReportPage({items:[entry],more:false}).items,[entry]);
 assert.throws(()=>parseProductReportPage({items:[entry,entry],more:false}));
 assert.throws(()=>parseProductReportPage({items:[{...entry,current:{...snapshot,offerId:13}}],more:false}));
});
test('prepares and submits the bound version, and rejects mixed case subjects',async()=>{
 let data={report:snapshot,version},seen;
 const context={api:{
  GET:async(path,options)=>{seen={path,options};return {response:{ok:true},data}},
  POST:async(path,options)=>{seen={path,options};return {response:{ok:true},data}}
 },writeHeaders:()=>({}),bounded:run=>run(new AbortController().signal)};
 const support=supportOperations(context),session={mode:'browser'};
 assert.deepEqual(await support.prepareProductReport(session,12),{report:snapshot,version});
 assert.equal(seen.path,'/me/support/product-reports/offers/{id}');
 data=supportCase;
 assert.deepEqual(await support.productReportByRequest(session,12,key),supportCase);
 assert.equal(seen.path,'/me/support/product-reports/requests/{requestId}');
 await assert.rejects(()=>support.productReportByRequest(session,13,key));
 const missing=supportOperations({...context,api:{...context.api,GET:async()=>({response:{status:404,ok:false}})}});
 assert.equal(await missing.productReportByRequest(session,12,key),null);
 assert.deepEqual(await support.createProductReport(session,12,key,version,'Wrong unit'),supportCase);
 assert.equal(seen.options.body.version,version);
 data={...supportCase,orderId:7};
 await assert.rejects(()=>support.createProductReport(session,12,key,version,'Wrong unit'));
 data={...supportCase,productReport:{...snapshot,offerId:13}};
 await assert.rejects(()=>support.createProductReport(session,12,key,version,'Wrong unit'));
 const catalog=productReportOperations(context);
 data={items:[entry],more:false};
 assert.deepEqual(await catalog.operatorProductReports(session),data);
 data={caseId:9,actorId:1,version,decision:'confirmed',reason:'Verified',current:snapshot,createdAt:date};
 assert.deepEqual(await catalog.reviewProductReport(session,9,key,version,'confirmed','Verified'),data);
 await assert.rejects(()=>catalog.reviewProductReport(session,9,key,version,'no_change','Verified'));
});
