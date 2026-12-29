import assert from 'node:assert/strict';
import test from 'node:test';
import {readOrderSafety} from './order-safety-batch.ts';

test('coalesces, deduplicates and bounds reads within one session',async()=>{
 const calls=[];
 const client={
  async participantOrderSafetyBatch(session,ids){calls.push([session,ids]);return ids.map(orderId=>({orderId,active:false}))},
  async participantOrderSafety(){throw new Error('unexpected single read')}
 };
 const a={},b={};
 const results=await Promise.all([
  ...Array.from({length:51},(_,i)=>readOrderSafety(client,a,i+1)),
  readOrderSafety(client,a,1),readOrderSafety(client,b,1)
 ]);
 assert.equal(results.length,53);
 assert.deepEqual(calls.map(([,ids])=>ids.length).sort((x,y)=>x-y),[1,1,50]);
 assert.equal(results[0].orderId,1);assert.equal(results[51].orderId,1);
});

test('isolates denied orders and fails closed on unavailable batches',async()=>{
 const denied=Object.assign(new Error('denied'),{status:404});
 const unavailable=Object.assign(new Error('unavailable'),{status:503});
 const calls=[];let error=denied;
 const client={
  async participantOrderSafetyBatch(){throw error},
  async participantOrderSafety(s,id){calls.push(id);if(id===2)throw denied;return {orderId:id,active:true}}
 };
 const session={};
 const results=await Promise.allSettled([readOrderSafety(client,session,1),readOrderSafety(client,session,2)]);
 assert.equal(results[0].value.active,true);assert.equal(results[1].status,'rejected');assert.deepEqual(calls,[1,2]);
 error=unavailable;await assert.rejects(readOrderSafety(client,session,3),unavailable);
 assert.deepEqual(calls,[1,2]);
});
