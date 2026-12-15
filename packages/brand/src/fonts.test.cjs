const {test}=require('node:test');
const assert=require('node:assert/strict');
const {createHash}=require('node:crypto');
const {readFileSync}=require('node:fs');
const {join}=require('node:path');
test('unmodified qualified Arabic and Latin typography assets and license',()=>{
 const expected={
  'ReadexPro_400Regular.ttf':'cf8d20680d810289ebbd85f219ecaf77d79a5a78094a1806ca1a42fcaf6fa81f',
  'ReadexPro_600SemiBold.ttf':'ce6367ca2ecc84c4281fa5c38620e9259ca18fad966cae020a88335dbb0d91c2',
  'ReadexPro_700Bold.ttf':'49876d8f5acf89135beabfe25216a4f29771d5e1ac45c382fa0e197d65da9273',
 };
 for(const [file,hash] of Object.entries(expected))assert.equal(createHash('sha256').update(readFileSync(join(__dirname,'fonts',file))).digest('hex'),hash);
 assert.match(readFileSync(join(__dirname,'fonts','OFL-ReadexPro.txt'),'utf8'),/SIL OPEN FONT LICENSE Version 1.1/);
});
