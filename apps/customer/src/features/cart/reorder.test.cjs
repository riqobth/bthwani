const test=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {editLine}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/cart/cart.js'));
const pack={id:1,storeId:7,title:'Pack',unit:'عبوة 250 غ',priceMinor:300,currency:'YER',stockQty:8};

test('reorder compares historical terms and merges only reviewed current offers',()=>{
 const {reorderRows,mergeReorder}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/cart/reorder.js'));
 const order={storeId:7,currency:'YER',items:[
  {itemId:1,title:'Pack',unit:'عبوة 250 غ',unitPriceMinor:250,quantity:2,lineTotalMinor:500},
  {itemId:2,title:'Milk',unit:'لتر',unitPriceMinor:100,quantity:3,lineTotalMinor:300},
  {itemId:3,title:'Bread',unit:'قطعة',unitPriceMinor:50,quantity:1,lineTotalMinor:50}
 ]};
 const rows=reorderRows(order,[pack,{...pack,id:2,title:'Milk',unit:'لتر',stockQty:1}]);
 assert.deepEqual(rows.map(r=>r.state),['changed','quantity','unavailable']);
 const cart=editLine({},pack,'3');
 const merged=mergeReorder(cart,rows,new Set([1]));
 assert.equal(merged[1].raw,'5');assert.equal(merged[1].expected.priceMinor,300);assert.equal(cart[1].raw,'3');
 assert.equal(mergeReorder(cart,rows,new Set([2])),null);
 assert.equal(mergeReorder(cart,rows,new Set([2]),new Map([[2,'1']]))[2].raw,'1');
 for(const raw of ['', '0', '-1', '1.5', '2', '10001']){
  assert.equal(mergeReorder(cart,rows,new Set([2]),new Map([[2,raw]])),null);
 }
 const limited=editLine({}, {...pack,id:2,title:'Milk',unit:'لتر'},'1');
 assert.equal(mergeReorder(limited,rows,new Set([2]),new Map([[2,'1']])),null);
 assert.equal(mergeReorder(cart,rows,new Set([99])),null);
 assert.equal(mergeReorder(editLine({}, {...pack,priceMinor:299},'3'),rows,new Set([1])),null);
 assert.equal(mergeReorder(editLine({},pack,'7'),rows,new Set([1])),null);
 assert.equal(mergeReorder(editLine({}, {...pack,id:4,currency:'USD'},'1'),rows,new Set([1])),null);
 assert.deepEqual(reorderRows(order,[{...pack,storeId:8}]).map(r=>r.state),['unavailable','unavailable','unavailable']);
});

test('suggested reorder quantity accounts for stock already in the cart',()=>{
 const {suggestReorderQuantity}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/cart/reorder.js'));
 const row={line:{itemId:1,quantity:6},offer:pack,state:'available'};
 assert.equal(suggestReorderQuantity(row,{}),6);
 assert.equal(suggestReorderQuantity(row,editLine({},pack,'5')),3);
 assert.equal(suggestReorderQuantity(row,editLine({},pack,'8')),0);
 assert.equal(suggestReorderQuantity(row,editLine({},pack,'invalid')),0);
 assert.equal(suggestReorderQuantity({...row,offer:undefined},{}),0);
});
