const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {parcelQuoteExpired,parcelQuoteTimeInput,parcelQuoteTimeInstant}=require(path.join(
 process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));

test('parcel quote deadlines round-trip Yemen time and reject invalid dates',()=>{
 const instant=parcelQuoteTimeInstant('2028-02-29T00:30');
 assert.equal(instant,'2028-02-28T21:30:00.000Z');
 assert.equal(parcelQuoteTimeInput(instant),'2028-02-29T00:30');
 for(const value of ['2027-02-29T10:00','2028-04-31T10:00','2028-01-01T25:00','bad'])
  assert.equal(parcelQuoteTimeInstant(value),null);
 const time=Date.parse(instant);
 assert.equal(parcelQuoteExpired(instant,time-1),false);
 assert.equal(parcelQuoteExpired(instant,time),true);
 assert.equal(parcelQuoteExpired(null,time),false);
});
