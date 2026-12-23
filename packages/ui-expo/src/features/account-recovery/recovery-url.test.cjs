const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {accountRecoveryUrl}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/ui-expo/src/features/account-recovery/recovery-url.js'));
test('native handoff accepts only configured secure recovery pages or local development origins',()=>{
 for(const url of ['https://customer.example/recovery','http://customer.localhost:60279/recovery','http://127.0.0.1:60279/recovery'])
  assert.equal(accountRecoveryUrl(url),url);
 for(const url of ['', 'javascript:alert(1)','http://customer.example/recovery','http://127.0.0.1:0/recovery',
  'https://user:secret@customer.example/recovery','https://customer.example/recovery?flow=secret',
  'https://customer.example/recovery#secret','https://customer.example/settings','http://localhost:60279/recovery',
  'http://customer.localhost.evil.test:60279/recovery'])
  assert.equal(accountRecoveryUrl(url),null);
});
