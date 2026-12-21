const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {mergeServiceHistory,isTerminalService}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'apps/customer/src/features/service-requests/service-history-search.js'));

test('refresh preserves loaded history and removes obsolete active work',()=>{
 const previous=[{id:8,status:'completed'},{id:7,status:'assigned'},{id:3,status:'cancelled'}];
 const incoming=[{id:9,status:'requested'},{id:7,status:'completed'}];
 assert.deepEqual(mergeServiceHistory(previous,incoming),[incoming[0],previous[0],incoming[1],previous[2]]);
 assert.equal(isTerminalService({id:1,status:'in_transit'}),false);
});

test('refresh recovers an older active service that finished beyond the first page',async()=>{
 const {readServiceRefresh}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
   'apps/customer/src/features/service-requests/service-history-search.js'));
 const finished={id:1,status:'completed'}, recent={id:30,status:'completed'};
 const queries=[];
 const rows=await readServiceRefresh(async query=>{
   queries.push(query);
   return query?.id?{active:[],items:[finished]}:{active:[],items:[recent]};
 },[{id:1,status:'assigned'},{id:2,status:'cancelled'}]);
 assert.deepEqual(queries,[undefined,{id:1}]);
 assert.deepEqual(rows,[recent,finished]);
});
