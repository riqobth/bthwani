import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,context,nextResolve){
 if((specifier.startsWith('./')||specifier.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(specifier))
  return nextResolve(`${specifier}.ts`,context);
 return nextResolve(specifier,context);
}});
const {parseStoreDiscoveryLocation,validLocationReviewReason}=await import('./store-discovery-location-validation.ts');

const location={city:'صنعاء',address:'شارع تجريبي',profileRevision:'3',revision:'7',
 latitude:15.3,longitude:44.2,pendingLatitude:null,pendingLongitude:null};
const review={storeId:1,beforeRevision:'5',afterRevision:'6',profileRevision:'3',
 actorId:2,decision:'approved',reason:'تم التحقق',reviewedAt:'2026-12-29T12:00:00Z'};

test('validate private review history and revision ordering',()=>{
 assert.deepEqual(parseStoreDiscoveryLocation({...location,reviews:[review]}).reviews,[review]);
 for(const reviews of [[{...review,afterRevision:'8'}],[{...review,reason:'bad\nreason'}],
  [{...review,actorId:0}],[review,review],[{...review,decision:'unknown'}]]){
  assert.throws(()=>parseStoreDiscoveryLocation({...location,reviews}));
 }
 assert.equal(validLocationReviewReason('  سبب  '),false);
 assert.equal(validLocationReviewReason('سبب المراجعة'),true);
});
