const test=require('node:test');
const assert=require('node:assert/strict');
const {dispatchRecoveryStep}=require('./dispatch-recovery.ts');
test('dispatch recovery only replays a matching next revision for server confirmation',()=>{
 const intent={kind:'target',revision:4,captainId:9};
 assert.equal(dispatchRecoveryStep(undefined,intent),'unavailable');
 assert.equal(dispatchRecoveryStep({revision:'4',deliveryStatus:'offered'},intent),'review');
 assert.equal(dispatchRecoveryStep({revision:'5',deliveryStatus:'offered'},intent),'replay');
 assert.equal(dispatchRecoveryStep({revision:'6',deliveryStatus:'offered'},intent),'review');
 assert.equal(dispatchRecoveryStep({revision:'5',deliveryStatus:'assigned'},intent),'review');
 assert.equal(dispatchRecoveryStep({revision:'bad'},intent),'unavailable');
 assert.equal(dispatchRecoveryStep({revision:'5',deliveryStatus:'offered'},{kind:'automatic',revision:4}),'replay');
});
