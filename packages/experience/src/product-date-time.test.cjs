const {test}=require('node:test');
const assert=require('node:assert/strict');
const formatter=import('./product-date-time.ts');

test('equivalent instants use Aden time regardless of input offset',async()=>{
 const {formatProductDateTime}=await formatter;
 const a=formatProductDateTime('2026-12-18T12:30:00Z',true);
 assert.equal(a,formatProductDateTime('2026-12-18T15:30:00+03:00',true));
 assert.equal(a,new Intl.DateTimeFormat('ar-YE',{calendar:'gregory',timeZone:'Asia/Aden',
  year:'numeric',month:'short',day:'numeric',hour:'numeric',minute:'2-digit',hour12:false
 }).format(new Date('2026-12-18T12:30:00Z')));
});
test('clock preference and invalid timestamps',async()=>{
 const {formatProductDateTime}=await formatter;
 const instant='2026-12-18T12:30:00Z';
 assert.notEqual(formatProductDateTime(instant,true),formatProductDateTime(instant,false));
 assert.equal(formatProductDateTime('invalid'),'—');
 assert.equal(formatProductDateTime(instant),formatProductDateTime(instant,undefined));
});
