const {test}=require('node:test');
const assert=require('node:assert/strict');
const {join}=require('node:path');
const {navigationGroups,operatorGroupFor}=process.env.BTHWANI_CLIENT_TEST_OUTPUT
 ?require(join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/operator/src/ui/navigation-groups.js'))
 :require('./navigation-groups.ts');

test('each workspace belongs to exactly one expected domain',()=>{
 const expected={
  workspace:['overview'],commerce:['stores','merchants','catalog','content-reviews'],
  marketing:['marketing-overview','marketing-campaigns','promotions','content-banners','marketing-results'],
  operations:['order-monitor','dispatch-monitor','captains','fleet','logistics','mobility'],finance:['wallets','ledger','return-payment-evidence'],
  support:['support'],reports:['analytics'],platform:['geography','policies','appearance'],account:['security'],
 };
 assert.ok(JSON.stringify(Object.fromEntries(navigationGroups.map(g=>[g.key,g.items.map(([key])=>key)])))===JSON.stringify(expected),'Unexpected workspace grouping');
 const keys=navigationGroups.flatMap(g=>g.items.map(([key])=>key));
 assert.equal(new Set(keys).size,keys.length);
 for(const [group,sections] of Object.entries(expected))for(const section of sections)assert.equal(operatorGroupFor(section),group);
 assert.equal(operatorGroupFor('unknown-section'),undefined);
});

test('workspace icons refer to the intended domain',()=>{
 const icons=Object.fromEntries(navigationGroups.flatMap(g=>g.items.map(([key,,icon])=>[key,icon])));
 assert.equal(icons.catalog,'catalog');
 assert.equal(icons['content-reviews'],'catalog');
 assert.equal(icons.promotions,'catalog');
 assert.equal(icons.security,'security');
 assert.equal(icons.policies,'security');
 for(const icon of Object.values(icons))assert.ok(icon.length>0);
});
