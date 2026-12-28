import assert from 'node:assert/strict';
import test from 'node:test';
import {publicLinkOrigin,storeLink} from './store-link.ts';

test('public links accept only complete secure origins or local development origins',()=>{
 assert.equal(publicLinkOrigin('https://customer.example/'),'https://customer.example');
 assert.equal(publicLinkOrigin('http://customer.localhost:60279'),'http://customer.localhost:60279');
 for(const origin of [undefined,'http://example.com','https://user:pass@example.com','https://example.com/path',
  'https://example.com?account=1','https://example.com#private','invalid'])
  assert.equal(publicLinkOrigin(origin),undefined);
});
test('Store links keep only the selected public identifiers',()=>{
 assert.equal(storeLink('https://customer.example',12,3),'https://customer.example/store/12?item=3');
 assert.equal(storeLink('https://customer.example',12,undefined,4),'https://customer.example/store/12?campaign=4');
 assert.equal(storeLink('https://customer.example',12,3,4),undefined);
 assert.equal(storeLink('https://customer.example',0),undefined);
});
