import test from 'node:test';
import assert from 'node:assert/strict';
import {createStoreScopeFence} from './store-scope-fence.ts';

test('switching away and back never accepts an earlier Store response',()=>{
 const fence=createStoreScopeFence(), client={}, session={};
 fence.bind(client,session,7,false);
 const first=fence.capture();
 fence.bind(client,session,8,false);
 const second=fence.capture();
 fence.bind(client,session,7,false);
 assert.equal(first(),false);
 assert.equal(second(),false);
 assert.equal(fence.capture()(),true);
});

test('session replacement, logout and explicit revocation fence pending responses',()=>{
 const fence=createStoreScopeFence(),client={},session={};
 fence.bind(client,session,7,false);
 const first=fence.capture();
 fence.bind(client,{},7,false);
 assert.equal(first(),false);
 const second=fence.capture();
 fence.bind(client,session,7,true);
 assert.equal(second(),false);
 const third=fence.capture();
 fence.invalidate();
 assert.equal(third(),false);
});

test('unchanged scope keeps in-flight work current',()=>{
 const fence=createStoreScopeFence(),client={},session={};
 fence.bind(client,session,7,false);
 const current=fence.capture();
 fence.bind(client,session,7,false);
 assert.equal(current(),true);
});

test('a delayed response cannot publish after a Store switch or revocation',async()=>{
 const fence=createStoreScopeFence(),client={},session={};
 fence.bind(client,session,7,false);
 const current=fence.capture();
 let complete;
 const pending=new Promise(resolve=>{complete=resolve;});
 const published=[];
 const read=pending.then(value=>{if(current())published.push(value);});
 fence.bind(client,session,8,false);
 fence.invalidate();
 complete('previous store');
 await read;
 assert.deepEqual(published,[]);
});
