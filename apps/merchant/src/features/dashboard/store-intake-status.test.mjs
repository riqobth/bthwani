import assert from 'node:assert/strict';
import test from 'node:test';
import {storeIntakeStatus} from './store-intake-status.ts';

const profile={stage:'published'};
const availability={acceptingOrders:true,scheduleEnabled:true,openNow:true,pickupEnabled:true,deliveryEnabled:false,serviceAreas:[]};
const readiness={suspended:false,contactOnly:false,enabled:true,saleable:true,orderable:true};
test('readiness distinguishes missing, paused, suspended, contact-only and unknown',()=>{
 assert.equal(storeIntakeStatus(profile,availability,readiness).orderable,true);
 assert.equal(storeIntakeStatus(profile,availability,null).orderable,false);
 assert.equal(storeIntakeStatus(profile,availability,null).complete,false);
 assert.deepEqual(storeIntakeStatus(profile,availability,{...readiness,enabled:false,saleable:false,orderable:false}).actions,['offers']);
 assert.deepEqual(storeIntakeStatus(profile,availability,{...readiness,saleable:false,orderable:false}).actions,['stock']);
 assert.deepEqual(storeIntakeStatus(profile,availability,{...readiness,orderable:false}).actions,['orderability']);
 assert.deepEqual(storeIntakeStatus(profile,{...availability,acceptingOrders:false},{...readiness,suspended:true,orderable:false}).actions,['suspended']);
 assert.deepEqual(storeIntakeStatus(profile,{...availability,acceptingOrders:false},{...readiness,contactOnly:true,orderable:false}).actions,[]);
 assert.equal(storeIntakeStatus(profile,availability,{...readiness,contactOnly:true,orderable:false}).orderable,false);
 assert.deepEqual(storeIntakeStatus({stage:'draft'},availability,{...readiness,enabled:false,saleable:false,orderable:false}).actions,['details']);
});

test('unpublished Stores lead to setup or review before operational settings',()=>{
 const paused={...availability,acceptingOrders:false,openNow:false,pickupEnabled:false};
 assert.deepEqual(storeIntakeStatus({stage:'draft'},paused,readiness).actions,['details']);
 assert.deepEqual(storeIntakeStatus({stage:'submitted'},paused,readiness).actions,['review']);
 assert.deepEqual(storeIntakeStatus(null,paused,readiness).actions,[]);
});
