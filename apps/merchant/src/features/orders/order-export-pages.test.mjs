import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {prepareOrderExport}=await import('./order-export-pages.ts');
const order=id=>({id,status:'completed',totalMinor:100,currency:'YER',items:[],phone:'+123456789'});
test('all pages are ordered and split without contact fields',async()=>{
 const rows=Array.from({length:101},(_,i)=>order(101-i)),cursors=[],progress=[];
 const result=await prepareOrderExport(async before=>{
  cursors.push(before);const remaining=rows.filter(row=>before===undefined||row.id<before);
  return {items:remaining.slice(0,20),more:remaining.length>20};
 },['id','status'],()=>true,n=>progress.push(n));
 assert.equal(result.count,101);assert.equal(result.files.length,2);
 assert.deepEqual(cursors,[undefined,82,62,42,22,2]);assert.equal(progress.at(-1),101);
 assert.ok(result.files.every(csv=>!csv.includes('+123456789')));
});
test('scope loss, denied pages and invalid cursors never return partial files',async()=>{
 let active=true;
 const cancelled=await prepareOrderExport(async()=>{active=false;return {items:[order(1)],more:false};},['id'],()=>active,()=>{});
 assert.equal(cancelled,null);
 await assert.rejects(()=>prepareOrderExport(async before=>{
  if(before!==undefined)throw Error('denied');return {items:[order(2)],more:true};
 },['id'],()=>true,()=>{}));
 await assert.rejects(()=>prepareOrderExport(async()=>({items:[order(2)],more:true}),['id'],()=>true,()=>{}));
 await assert.rejects(()=>prepareOrderExport(async()=>({items:[],more:true}),['id'],()=>true,()=>{}));
 assert.deepEqual(await prepareOrderExport(async()=>({items:[],more:false}),['id'],()=>true,()=>{}),{files:[],count:0});
});
