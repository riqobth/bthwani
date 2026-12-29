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
const {inquiryOperations}=await import('./inquiries.ts');
const base={id:5,role:'customer',body:'رسالة صوتية',sentAt:'2026-12-29T00:00:00Z',audio:true};
const audio={mediaType:'audio/webm',base64:'AAAAAAAAAAAAAAAA'};
const pdf={base64:Buffer.from('%PDF-1.7 synthetic %%EOF').toString('base64')};
const requestId='00000000-0000-4000-8000-000000000001';
function fixture(data,status=200){
 const calls=[];
 const request=async(path,options)=>{calls.push({path,options});return {response:{ok:status===200,status},data}};
 return {calls,operations:inquiryOperations({api:{GET:request,POST:request},
  writeHeaders:()=>({}),bounded:run=>run(new AbortController().signal)})};
}
test('sends audio and PDF through scoped inquiry messages',async()=>{
 const a=fixture(base);
 assert.deepEqual(await a.operations.sendInquiry({},2,undefined,{requestId,body:base.body,audio}),base);
 assert.deepEqual(a.calls[0].options.body,{requestId,body:base.body,audioType:audio.mediaType,audioBase64:audio.base64});
 const d=fixture({...base,role:'merchant',body:'مستند PDF',audio:undefined,document:true,itemId:4,itemTitle:'Synthetic item'});
 await d.operations.sendInquiry({},2,3,{requestId,body:'مستند PDF',document:pdf,itemId:4});
 assert.equal(d.calls[0].path,'/stores/{id}/inquiries/{inquiryId}');
 assert.equal(d.calls[0].options.body.documentBase64,pdf.base64);
 await assert.rejects(a.operations.sendInquiry({},2,undefined,{requestId,body:base.body,audio,document:pdf}),{status:400});
});
test('checks attachment type and authorization on readback',async()=>{
 const a=fixture(audio);
 assert.deepEqual(await a.operations.inquiryAttachment({},2,3,5,'audio'),{kind:'audio',value:audio});
 assert.deepEqual(a.calls[0].options.params.path,{id:2,inquiryId:3,messageId:5,media:'audio'});
 const d=fixture({mediaType:'application/pdf',...pdf});
 assert.deepEqual(await d.operations.inquiryAttachment({},2,undefined,5,'document'),{kind:'document',value:pdf});
 await assert.rejects(d.operations.inquiryAttachment({},2,undefined,5,'audio'),{status:503});
 await assert.rejects(fixture({},404).operations.inquiryAttachment({},2,3,5,'document'),{status:404});
 await assert.rejects(fixture({...base,document:true}).operations.inquiryPage({},2),{status:503});
});
