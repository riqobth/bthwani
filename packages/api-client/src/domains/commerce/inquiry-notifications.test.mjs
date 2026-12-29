import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({
 resolve(specifier,context,nextResolve){
  if((specifier.startsWith('./')||specifier.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(specifier))
   return nextResolve(`${specifier}.ts`,context);
  return nextResolve(specifier,context);
 }
});
const {inquiryNotificationOperations}=await import('./inquiry-notifications.ts');
const item={id:9,storeId:2,inquiryId:3,sentAt:'2026-12-29T00:00:00Z',read:false};
function fixture(data,status=200){
 const calls=[];
 const operations=inquiryNotificationOperations({
  api:{GET:async(path,options)=>{calls.push({path,options});return {response:{ok:status===200,status},data}}},
  writeHeaders:()=>({'X-Merchant-Context':'test'}),
  bounded:run=>run(new AbortController().signal)
 });
 return {calls,read:operations.inquiryNotifications};
}
test('reads metadata in the requested scope and cursor',async()=>{
 const {calls,read}=fixture({items:[item],more:false});
 assert.deepEqual(await read({},2,10),{items:[item],more:false});
 assert.equal(calls[0].path,'/inquiry-notifications');
 assert.deepEqual(calls[0].options.params.query,{storeId:2,before:10});
});
test('rejects invalid scopes, denied responses and malformed or out-of-scope pages',async()=>{
 await assert.rejects(fixture({items:[],more:false}).read({},0),{status:400});
 await assert.rejects(fixture({items:[],more:false},403).read({},2),{status:403});
 for(const data of [
  {items:[{...item,storeId:4}],more:false},
  {items:[{...item,body:'private'}],more:false},
  {items:[item,item],more:false},
  {items:[{...item,sentAt:'invalid'}],more:false},
  {items:[item],more:true},
 ])await assert.rejects(fixture(data).read({},2),{status:503});
 await assert.rejects(fixture({items:[item],more:false}).read({},2,9),{status:503});
});
