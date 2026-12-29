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
const {messageOperations,validConversationVisual}=await import('./messages.ts');
const {inquiryOperations}=await import('./inquiries.ts');
const image={mediaType:'image/png',base64:Buffer.from([0x89,0x50,0x4e,0x47,13,10,26,10,0,0,0,0]).toString('base64')};
const video={mediaType:'video/mp4',base64:Buffer.from([0,0,0,16,102,116,121,112,105,115,111,109,0,0,0,0]).toString('base64')};
const message={id:9,role:'customer',body:'صورة',sentAt:'2026-12-29T00:00:00Z',image:true};
const requestId='00000000-0000-4000-8000-000000000001';
function fixture(data,status=200){
 const calls=[];
 const request=async(path,options)=>{calls.push({path,options});return {response:{ok:status===200,status},data}};
 const context={api:{GET:request,POST:request},writeHeaders:()=>({}),bounded:run=>run(new AbortController().signal)};
 return {calls,orders:messageOperations(context),inquiries:inquiryOperations(context)};
}
test('validates declared visual type and bounded encoding',()=>{
 assert.equal(validConversationVisual(image),true);assert.equal(validConversationVisual(video),true);
 assert.equal(validConversationVisual({...image,mediaType:'image/jpeg'}),false);
 assert.equal(validConversationVisual({...image,base64:'!'}),false);
 assert.equal(validConversationVisual({...image,base64:'A'.repeat(1398108)}),false);
});
test('sends scoped order and inquiry visuals with consistent flags',async()=>{
 const a=fixture(message);
 assert.deepEqual(await a.orders.sendOrderVisual({},1,undefined,requestId,image),message);
 assert.equal(a.calls[0].options.body.visualType,'image/png');
 await a.inquiries.sendInquiry({},2,undefined,{requestId,body:'صورة',visual:image,itemId:3}).then(
  ()=>assert.fail('missing item context should be rejected'),e=>assert.equal(e.status,503));
 const b=fixture({...message,itemId:3,itemTitle:'منتج'});
 await b.inquiries.sendInquiry({},2,undefined,{requestId,body:'صورة',visual:image,itemId:3});
 assert.equal(b.calls[0].options.body.itemId,3);
 await assert.rejects(a.inquiries.sendInquiry({},2,undefined,{requestId,body:'صورة',visual:image,document:{base64:'x'}}),{status:400});
});
test('reads only the requested visual kind and rejects mixed flags',async()=>{
 const a=fixture(image);
 assert.deepEqual(await a.orders.orderVisual({},1,2,9,'image'),image);
 assert.equal(a.calls[0].path,'/stores/{id}/orders/{orderId}/messages/{messageId}/visual/{kind}');
 assert.deepEqual(await a.inquiries.inquiryAttachment({},2,3,9,'image'),{kind:'visual',value:image});
 await assert.rejects(a.orders.orderVisual({},1,undefined,9,'video'),{status:503});
 await assert.rejects(fixture({...message,video:true}).orders.orderMessages({},1),{status:503});
 await assert.rejects(fixture({},404).inquiries.inquiryAttachment({},2,3,9,'image'),{status:404});
});
