const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
if(!process.env.BTHWANI_CLIENT_TEST_OUTPUT)registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const load=name=>process.env.BTHWANI_CLIENT_TEST_OUTPUT
 ?Promise.resolve(require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/validation',name+'.js')))
 :import(pathToFileURL(path.join(__dirname,'validation',name+'.ts')).href);
const vehicle={vehicleType:'car',plateNumber:'ABC-123',makeModel:'Sedan',color:'white'};

test('assigned vehicle accepts only the complete task-scoped snapshot',async()=>{
 const {parseAssignedVehicle}=await load('assigned-vehicle');
 assert.deepEqual(parseAssignedVehicle(vehicle),vehicle);
 assert.equal(parseAssignedVehicle(undefined),undefined);
 for(const invalid of [null,{}, {...vehicle,vehicleId:7}, {...vehicle,plateNumber:''},
  {...vehicle,vehicleType:'truck'}, {...vehicle,color:' white'}, {...vehicle,makeModel:'x'.repeat(81)}])
  assert.throws(()=>parseAssignedVehicle(invalid),e=>e.status===503);
});

test('Captain board rejects partial or unexpected bindings and preserves captured snapshots',async()=>{
 const {parseTasks}=await load('fulfillment');
 const offered={orderId:1,storeId:2,revision:'3',stage:'offered',offerSeconds:60,targeted:true,
  vehicleId:4,selectionRevision:5,identityRevision:6};
 assert.deepEqual(parseTasks([offered])[0],offered);
 assert.throws(()=>parseTasks([{...offered,identityRevision:undefined}]),e=>e.status===503);
 assert.throws(()=>parseTasks([{...offered,targeted:undefined}]),e=>e.status===503);
 assert.throws(()=>parseTasks([{...offered,assignedVehicle:vehicle}]),e=>e.status===503);
 const assigned={orderId:1,storeId:2,revision:'4',stage:'assigned',vehicleId:4,
  selectionRevision:5,identityRevision:6,assignedVehicle:vehicle};
 assert.deepEqual(parseTasks([assigned])[0],assigned);
});
