const {test}=require('node:test');
const assert=require('node:assert/strict');
const {captainUpdateNeedsReadback}=require('./captain-update-recovery.ts');
test('uncertain captain writes require a fresh account read',()=>{
 for(const status of [undefined,408,429,500,502,503,504])assert.equal(captainUpdateNeedsReadback(status),true);
 for(const status of [400,401,403,404,409])assert.equal(captainUpdateNeedsReadback(status),false);
});
