const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {searchMissionHistoryPage}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/captain/src/features/delivery/mission-history-search.js'));
test('filters only the loaded mission page by exact safe order or Store number',()=>{
 const items=[{orderId:12,storeId:3},{orderId:21,storeId:4}];
 assert.equal(searchMissionHistoryPage(items,' '),items);
 assert.deepEqual(searchMissionHistoryPage(items,'١٢'),[items[0]]);
 assert.deepEqual(searchMissionHistoryPage(items,'٤'),[items[1]]);
 for(const query of ['1e2','0','-1','12.5','9007199254740992','99'])
  assert.deepEqual(searchMissionHistoryPage(items,query),[]);
});
