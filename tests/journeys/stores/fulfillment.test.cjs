const {test}=require('node:test');
const assert=require('node:assert/strict');
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
test('fulfillment choices reflect coverage and independent sources',async()=>{
 const file=path.resolve(__dirname,'../../../apps/customer/src/features/stores/store-fulfillment.ts');
 const {storeFulfillment}=await import(pathToFileURL(file).href);
 const base={pickupEnabled:true,deliveryEnabled:true,storeDeliveryEnabled:true,platformDeliveryEnabled:false,
  serviceAreas:[],acceptingOrders:false,scheduleEnabled:false,openNow:true};
 assert.deepEqual(storeFulfillment(base),{pickup:true,delivery:false,deliveryReason:'no-areas',
  storeDelivery:false,platformDelivery:false});
 const covered={...base,serviceAreas:[{serviceAreaId:5}],platformDeliveryEnabled:true};
 assert.deepEqual(storeFulfillment(covered),{pickup:true,delivery:true,deliveryReason:null,
  storeDelivery:true,platformDelivery:true});
 assert.deepEqual(storeFulfillment(covered),storeFulfillment({...covered,acceptingOrders:true}));
 assert.deepEqual(storeFulfillment({...covered,pickupEnabled:false,deliveryEnabled:false}),
  {pickup:false,delivery:false,deliveryReason:'disabled',storeDelivery:false,platformDelivery:false});
 assert.equal(storeFulfillment({...covered,storeDeliveryEnabled:false}).platformDelivery,true);
 assert.equal(storeFulfillment({...covered,storeDeliveryEnabled:false}).storeDelivery,false);
 assert.equal(storeFulfillment({...covered,platformDeliveryEnabled:false}).platformDelivery,false);

});
