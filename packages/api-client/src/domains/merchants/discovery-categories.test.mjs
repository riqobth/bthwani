import assert from 'node:assert/strict';
import test from 'node:test';
import {registerHooks} from 'node:module';

registerHooks({resolve(specifier,context,nextResolve){
 if((specifier.startsWith('./')||specifier.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(specifier))
  return nextResolve(specifier+'.ts',context);
 return nextResolve(specifier,context);
}});

const {discoveryCategoryOperations}=await import('./discovery-categories.ts');

function fixture(data,status=200){
 const calls=[];
 const invoke=async(method,...args)=>{calls.push([method,...args]);return {data,response:{ok:status>=200&&status<300,status}}};
 const api={GET:(...args)=>invoke('GET',...args),PUT:(...args)=>invoke('PUT',...args),POST:(...args)=>invoke('POST',...args)};
 const ops=discoveryCategoryOperations({api,headers:()=>({session:'read'}),writeHeaders:()=>({session:'write'}),bounded:fn=>fn(new AbortController().signal)});
 return {calls,ops};
}

test('reads reservation category assignments with independent zero revision',async()=>{
 const row={id:4,name:'منتجع',stage:'published',categoryId:null,revision:'0'};
 const f=fixture([row]);
 assert.deepEqual(await f.ops.operatorStoreReservationCategoryAssignments({},0),[row]);
 assert.equal(f.calls[0][1],'/operator/store-reservation-category-assignments');
 assert.deepEqual(f.calls[0][2].params.query,{after:0});
});

test('creates the new destination through the existing category contract',async()=>{
 const input={requestId:'00000000-0000-4000-8000-000000000101',nameAr:'العروض والحجوزات',destination:'reservations',icon:'tag',sortOrder:600,active:true,parentId:null};
 const result={...input,id:6,revision:'1'};
 const f=fixture(result);
 assert.deepEqual(await f.ops.createOperatorDiscoveryCategory({},input),result);
 assert.equal(f.calls[0][1],'/operator/discovery-categories');
 assert.deepEqual(f.calls[0][2].body,input);
});


test('category parser preserves only a reservation root as a valid parent',async()=>{
 const parent={id:6,nameAr:'الحجوزات',destination:'reservations',icon:'tag',sortOrder:1,active:true,revision:'1',parentId:null};
 const child={...parent,id:7,nameAr:'إقامة',parentId:6};
 const f=fixture([parent,child]);
 assert.deepEqual(await f.ops.publicDiscoveryCategories(),[parent,child]);
 const invalid=fixture([parent,{...child,parentId:7}]);
 await assert.rejects(invalid.ops.publicDiscoveryCategories(),{status:503});
});

test('assigns or clears a reservation category without changing Store category contract',async()=>{
 const f=fixture({categoryId:null,revision:'2'});
 assert.equal(await f.ops.assignOperatorStoreReservationCategory({},4,null,'1'),'2');
 assert.equal(f.calls[0][0],'PUT');
 assert.equal(f.calls[0][1],'/operator/stores/{id}/reservation-category');
 assert.deepEqual(f.calls[0][2].params.path,{id:4});
 assert.deepEqual(f.calls[0][2].body,{categoryId:null,revision:'1'});
});

test('rejects malformed assignment revisions and Store rows',async()=>{
 const f=fixture({categoryId:3,revision:'2'});
 for(const revision of ['', '-1', '01', '9007199254740992'])
  await assert.rejects(f.ops.assignOperatorStoreReservationCategory({},4,3,revision),{status:400});
 await assert.rejects(f.ops.operatorStoreReservationCategoryAssignments({},0),{status:503});
});
