import assert from 'node:assert/strict';
import test from 'node:test';
import {createCatalogPreview,updateCatalogPreview} from './catalog-session.ts';

test('catalog preview changes are isolated and can be reset',()=>{
 const initial=createCatalogPreview('market');
 const selected=updateCatalogPreview(initial,{type:'quantity',id:1,quantity:2,available:3});
 const favorite=updateCatalogPreview(selected,{type:'favorite',id:1});
 const page=updateCatalogPreview(favorite,{type:'navigate',screen:'browse'});
 assert.deepEqual(initial,{screen:'market',quantities:{},favorites:[]});
 assert.deepEqual(page,{screen:'browse',quantities:{1:2},favorites:[1]});
 assert.deepEqual(updateCatalogPreview(page,{type:'reset',screen:'market'}),initial);
 assert.deepEqual(updateCatalogPreview(page,{type:'favorite',id:1}).favorites,[]);
});

test('catalog preview rejects invalid and unavailable quantities',()=>{
 const initial=createCatalogPreview('product');
 for(const [id,quantity,available] of [[0,1,3],[1,-1,3],[1,4,3],[1,1.5,3],[1,10001,20000],[1,1,NaN]]){
  assert.equal(updateCatalogPreview(initial,{type:'quantity',id,quantity,available}),initial);
 }
 const selected=updateCatalogPreview(initial,{type:'quantity',id:1,quantity:3,available:3});
 assert.deepEqual(updateCatalogPreview(selected,{type:'quantity',id:1,quantity:0,available:3}).quantities,{});
});
