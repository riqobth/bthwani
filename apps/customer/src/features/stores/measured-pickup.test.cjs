const test=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {centralMeasuredPickup,currentMeasuredPickup,defaultMeasuredPickup,measuredPickupSelection}=
 require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/stores/measured-pickup.js'));
const branch={branchId:'branch',revision:'3',name:'فرع',cityName:'عدن',serviceAreaName:'المعلا',address:'شارع 1'};
const store={name:'متجر',city:'عدن',address:'شارع 2',pickupLocations:[branch]};

test('measured pickup retains the reviewed location and requires a new selection after a change',()=>{
 const selected=defaultMeasuredPickup(store,{centralAvailableBase:0,pickupStock:[{branchId:'branch'}]});
 assert.deepEqual(measuredPickupSelection(selected),{branchId:'branch',revision:'3'});
 assert.equal(currentMeasuredPickup(store,selected),true);
 for(const changed of [{revision:'4'},{address:'شارع جديد'},{cityName:'تعز'},{serviceAreaName:'صيرة'}]){
  assert.equal(currentMeasuredPickup({...store,pickupLocations:[{...branch,...changed}]},selected),false);
 }
 assert.equal(currentMeasuredPickup({...store,pickupLocations:[]},selected),false);
 const central=centralMeasuredPickup(store);
 assert.equal(measuredPickupSelection(central),undefined);
 assert.equal(currentMeasuredPickup({...store,address:'شارع جديد'},central),false);
 assert.equal(defaultMeasuredPickup({...store,pickupLocations:[branch,{...branch,branchId:'other'}]},
  {centralAvailableBase:0,pickupStock:[{branchId:'branch'},{branchId:'other'}]}),undefined);
 assert.equal(currentMeasuredPickup(store,undefined),false);
});
