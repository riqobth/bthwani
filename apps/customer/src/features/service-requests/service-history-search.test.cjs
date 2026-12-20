const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {searchServiceHistory,serviceHistoryPage}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
  'apps/customer/src/features/service-requests/service-history-search.js'));

test('searches terminal service history by exact Arabic or Latin number and keeps active work visible',()=>{
  const items=[{id:12,status:'completed'},{id:21,status:'cancelled'},{id:3,status:'in_transit'}];
  assert.equal(searchServiceHistory(items,' '),items);
  assert.deepEqual(searchServiceHistory(items,'١٢'),[items[0],items[2]]);
  assert.deepEqual(searchServiceHistory(items,'21'),[items[1],items[2]]);
  for(const query of ['1e2','-12','0','12.5','9007199254740992'])
    assert.deepEqual(searchServiceHistory(items,query),[items[2]]);
  assert.deepEqual(searchServiceHistory([{id:9,status:'delivered'}],'9'),[{id:9,status:'delivered'}]);
});

test('limits rendered history without hiding active services or matching older numbers',()=>{
  const items=[{id:8,status:'completed'},{id:7,status:'assigned'},{id:6,status:'cancelled'},
    {id:5,status:'in_transit'},{id:4,status:'delivered'}];
  assert.deepEqual(serviceHistoryPage(items,'',1),{visible:[items[0],items[1],items[3]],hasMore:true});
  assert.deepEqual(serviceHistoryPage(items,'٤',1),{visible:[items[1],items[3],items[4]],hasMore:false});
  assert.deepEqual(serviceHistoryPage(items,'',3),{visible:items,hasMore:false});
});
