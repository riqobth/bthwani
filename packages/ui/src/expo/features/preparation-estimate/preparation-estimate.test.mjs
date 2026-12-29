import test from 'node:test';
import assert from 'node:assert/strict';
import {currentPreparationEstimate,preparationEstimateLabel} from './preparation-estimate.ts';

test('read is scoped to the current client, store and retry',()=>{
 const client={},other={};
 const read={client,storeId:4,attempt:0,kind:'ready',value:{storeId:4,revision:'1',minutes:15}};
 assert.equal(currentPreparationEstimate(read,client,4,0),read);
 assert.equal(currentPreparationEstimate(read,other,4,0),undefined);
 assert.equal(currentPreparationEstimate(read,client,5,0),undefined);
 assert.equal(currentPreparationEstimate(read,client,4,1),undefined);
});
test('unconfigured and failed reads remain distinct',()=>{
 const client={};
 const empty={client,storeId:4,attempt:0,kind:'ready',value:null};
 const failed={client,storeId:4,attempt:0,kind:'failed'};
 assert.equal(currentPreparationEstimate(empty,client,4,0).value,null);
 assert.equal(currentPreparationEstimate(failed,client,4,0).kind,'failed');
});
test('label describes an estimate',()=>{
 assert.equal(preparationEstimateLabel(15),'الوقت التقديري لتجهيز الطلب · 15 دقيقة');
});

test('order estimate is scoped to client, session, order and retry',async()=>{
 const {currentOrderPreparationEstimate}=await import('./preparation-estimate.ts');
 const client={},session={};
 const read={client,session,orderId:2,attempt:0,kind:'ready',value:{orderId:2,revision:'3',minutes:20}};
 assert.equal(currentOrderPreparationEstimate(read,client,session,2,0),read);
 assert.equal(currentOrderPreparationEstimate(read,{},session,2,0),undefined);
 assert.equal(currentOrderPreparationEstimate(read,client,{},2,0),undefined);
 assert.equal(currentOrderPreparationEstimate(read,client,session,3,0),undefined);
 assert.equal(currentOrderPreparationEstimate(read,client,session,2,1),undefined);
});
