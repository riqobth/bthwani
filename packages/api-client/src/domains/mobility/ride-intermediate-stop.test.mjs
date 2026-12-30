import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
  try{return next(specifier,context)}catch(error){
    if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
    throw error;
  }
}});
const {mobilityOperations}=await import('./mobility.ts');
const stop={areaId:5,address:'Stop',latitude:15.005,longitude:44.02};
const input={requestId:'00000000-0000-4000-8000-000000000001',pickupAreaId:2,pickupAddress:'A',dropoffAreaId:3,dropoffAddress:'B',
  pickupLatitude:15,pickupLongitude:44,dropoffLatitude:15.01,dropoffLongitude:44.01,vehicleClass:'economy',intermediateStop:stop};
const ride={...input,id:1,customerPersonId:4,revision:1,status:'requested',fareMinor:null,fareCurrency:null,createdAt:'now',updatedAt:'now'};
test('ride requests and readbacks require a complete valid stop and all route coordinates',async()=>{
  const calls=[];
  const ops=mobilityOperations({bounded:fn=>fn('signal'),headers:()=>({}),writeHeaders:()=>({}),api:{
    POST:async(path,options)=>{calls.push(options.body);return {response:{ok:true},data:ride}},
    GET:async()=>({response:{ok:true},data:[ride]})
  }});
  assert.equal((await ops.requestRide({},input)).intermediateStop.address,'Stop');
  assert.equal((await ops.customerRides({}))[0].intermediateStop.address,'Stop');
  for(const bad of [{...input,intermediateStop:{...stop,latitude:null}}, {...input,intermediateStop:{...stop,longitude:181}},
    {...input,pickupLatitude:null,pickupLongitude:null}, {...input,intermediateStop:{...stop,address:''}},
    {...input,intermediateStop:{...stop,extra:'private'}}]){
    await assert.rejects(ops.requestRide({},bad),{status:400});
  }
  assert.equal(calls.length,1);
});
