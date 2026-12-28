import assert from 'node:assert/strict';
import test from 'node:test';
import {encodeSharedList,decodeSharedList} from './shared-list-code.ts';

test('links retain only public store, offer and quantity identifiers',()=>{
 const lines=[{storeId:7,itemId:12,quantity:3},{storeId:9,itemId:15,quantity:1}];
 const encoded=encodeSharedList(lines);
 assert.equal(encoded,'1~7.12.3~9.15.1');
 assert.deepEqual(decodeSharedList(encoded),lines);
});
test('rejects malformed, duplicate, excessive and unsafe values',()=>{
 for(const value of ['', '2~7.12.3','1~7.12.0','1~7.12.10001','1~7.12.1~7.12.2',
  '1~7.9007199254740992.1','1~7.12.1.secret','1~07.12.1','1~7.12.1~'])
  assert.equal(decodeSharedList(value),null);
 assert.equal(encodeSharedList([]),null);
 assert.equal(encodeSharedList([{storeId:1,itemId:2,quantity:1},{storeId:1,itemId:2,quantity:1}]),null);
});
test('bounds the number of shared lines and stores without losing valid limits',()=>{
 const lines=Array.from({length:50},(_,i)=>({storeId:i%10+1,itemId:i+1,quantity:10000}));
 assert.deepEqual(decodeSharedList(encodeSharedList(lines)),lines);
 assert.equal(encodeSharedList([...lines,{storeId:1,itemId:51,quantity:1}]),null);
 assert.equal(encodeSharedList(Array.from({length:11},(_,i)=>({storeId:i+1,itemId:i+1,quantity:1}))),null);
 assert.equal(decodeSharedList('1~1.1.1'.repeat(500)),null);
});
