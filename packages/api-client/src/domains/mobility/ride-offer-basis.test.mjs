import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {rideOfferOperations}=await import('./ride-offers.ts');
const {createClientContext}=await import('../../client-context.ts');
const offer={id:2,rideId:1,captainId:3,amountMinor:30000,ceilingMinor:160000,currency:'YER',expiresAt:'2099-01-01T00:00:00Z',selected:false};
const estimate={vehicleClass:'economy',currency:'YER',distanceKm:1.2,baseFareMinor:50000,perKmRateMinor:25000,
 distanceFareMinor:30000,minimumFareMinor:80000,minimumApplied:false,estimatedTotalMinor:80000,isEstimate:true,
 basisSummary:'أساس التقدير',disclaimer:'تقدير'};
function operations(entry){
 const calls=[],context=createClientContext('https://api.example','https://identity.example','native');
 return {calls,ops:rideOfferOperations({...context,api:{GET:async(path,options)=>{
  calls.push({path,options});
  return {response:{ok:true},data:{revision:1,autoCeilingMinor:null,offers:[entry]}};
 }}},v=>v)};
}
const session={mode:'native',token:'test-token'};
test('customer offer basis preserves route, minimum and legacy absence',async()=>{
 for(const entry of [{offer,estimate},{offer,minimumFareMinor:80000},{offer}]){
  const {ops,calls}=operations(entry);
  const result=await ops.customerRideOffersWithBasis(session,1);
  assert.deepEqual(result.offers,[entry]);
  assert.equal(calls[0].path,'/mobility/ride-offers/{id}/basis');
  assert.equal(calls[0].options.cache,'no-store');
 }
});
test('reject inconsistent or ambiguous basis',async()=>{
 for(const entry of [{offer,estimate,minimumFareMinor:80000},{offer,estimate:{...estimate,currency:'USD'}},
  {offer,estimate:{...estimate,estimatedTotalMinor:90000}},{offer,minimumFareMinor:1},{offer,privateNote:'x'}]){
  await assert.rejects(operations(entry).ops.customerRideOffersWithBasis(session,1),{status:503});
 }
});
