import assert from 'node:assert/strict';
import test from 'node:test';
import {changeListing,createListing} from './classified-listing-study.ts';

test('listing publication and inquiries require review and an unexpired term',()=>{
  const draft=createListing({title:'دراجة للبيع',city:'الرياض',category:'goods'},7);
  assert.throws(()=>changeListing(draft,'approve',0));
  const pending=changeListing(draft,'submit',0);
  const published=changeListing(pending,'approve',1);
  assert.equal(changeListing(published,'inquire',6).inquiries,1);
  assert.throws(()=>changeListing(published,'inquire',7));
  assert.equal(changeListing(published,'expire',7).state,'expired');
});
