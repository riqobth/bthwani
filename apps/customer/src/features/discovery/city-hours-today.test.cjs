const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {cityHoursToday}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/customer/src/features/discovery/city-hours-today.js'));

test('city schedule uses the Aden calendar and includes overnight carry',()=>{
 const hours=[
  [{opensAt:'22:00',closesAt:'02:00'}],
  [{opensAt:'09:00',closesAt:'17:00'}],[],[],[],[],[]
 ];
 assert.deepEqual(cityHoursToday(hours,new Date('2026-12-27T21:30:00Z')),[
  {opensAt:'00:00',closesAt:'02:00'},{opensAt:'09:00',closesAt:'17:00'}
 ]);
 assert.deepEqual(cityHoursToday(hours,new Date('2026-12-27T18:00:00Z')),[
  {opensAt:'22:00',closesAt:'24:00'}
 ]);
 assert.deepEqual(cityHoursToday(hours,new Date('2026-12-29T12:00:00Z')),[]);
});
