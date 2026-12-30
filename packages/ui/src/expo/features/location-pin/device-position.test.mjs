import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {requestDevicePosition}=await import('./device-position.ts');

test('browser position requires a fresh foreground result and preserves denial',async()=>{
 const descriptor=Object.getOwnPropertyDescriptor(globalThis,'navigator');
 try{
  let options;
  Object.defineProperty(globalThis,'navigator',{configurable:true,value:{geolocation:{
   getCurrentPosition(success,_failure,opts){
    options=opts;success({coords:{latitude:15,longitude:44,accuracy:9},timestamp:123456});
   },
  }}});
  assert.deepEqual(await requestDevicePosition(),{point:{latitude:15,longitude:44},accuracy:9,timestamp:123456});
  assert.equal(options.maximumAge,0);
  globalThis.navigator.geolocation.getCurrentPosition=(_success,failure)=>failure({code:1});
  assert.equal(await requestDevicePosition(),null);
  globalThis.navigator.geolocation.getCurrentPosition=(_success,failure)=>failure({code:2});
  await assert.rejects(requestDevicePosition());
 }finally{
  if(descriptor)Object.defineProperty(globalThis,'navigator',descriptor);else delete globalThis.navigator;
 }
});
