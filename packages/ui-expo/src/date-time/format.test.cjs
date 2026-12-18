const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {formatProductDateTime}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/ui-expo/src/date-time/format.js'));

test('equivalent instants use Aden time regardless of input offset',()=>{
 const a=formatProductDateTime('2026-12-18T12:30:00Z',true);
 assert.equal(a,formatProductDateTime('2026-12-18T15:30:00+03:00',true));
 assert.equal(a,new Intl.DateTimeFormat('ar-YE',{calendar:'gregory',timeZone:'Asia/Aden',
  year:'numeric',month:'short',day:'numeric',hour:'numeric',minute:'2-digit',hour12:false
 }).format(new Date('2026-12-18T12:30:00Z')));
});
test('clock preference and invalid timestamps',()=>{
 const instant='2026-12-18T12:30:00Z';
 assert.notEqual(formatProductDateTime(instant,true),formatProductDateTime(instant,false));
 assert.equal(formatProductDateTime('invalid'),'—');
 assert.equal(formatProductDateTime(instant),formatProductDateTime(instant,undefined));
});
