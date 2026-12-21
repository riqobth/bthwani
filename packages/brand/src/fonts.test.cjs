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
  'Cairo_400Regular.ttf':'44786a38e27c58262cbd65341beda4fa4f6c7085ec42e830b35ba1ae37807030',
  'Cairo_600SemiBold.ttf':'3fe2e182a88a5d64a96b289fd1c518bdc9b14ec91525a03990c35e91f7863a2a',
  'Cairo_700Bold.ttf':'a0e58d71b85b15902ea87914d8e31a6d22da48ac2db70213dcfd1a7dad3f198a',
  'IBMPlexSansArabic_400Regular.ttf':'93ac94c4b3174176d410381b86c19891086a091c3c8da940ca65d85aa6a4f8a4',
  'IBMPlexSansArabic_600SemiBold.ttf':'a45026a12d679d08bc1c28ca454aeb6aede0548e34addcc8a1141a6ef74dcbe4',
  'IBMPlexSansArabic_700Bold.ttf':'44f73c1db689f2aac357cae39ef439d0705bd700b7d02e8d3f0079cda5a95e5f',
 };
 for(const [file,hash] of Object.entries(expected))assert.equal(createHash('sha256').update(readFileSync(join(__dirname,'fonts',file))).digest('hex'),hash);
 for(const license of ['OFL-ReadexPro.txt','OFL-cairo.txt','OFL-ibm-plex-sans-arabic.txt'])
  assert.match(readFileSync(join(__dirname,'fonts',license),'utf8'),/SIL OPEN FONT LICENSE Version 1.1/i);
});
