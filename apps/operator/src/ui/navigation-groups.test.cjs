const {test}=require('node:test');
const assert=require('node:assert/strict');
const {join}=require('node:path');
const {navigationGroups,operatorGroupFor,personalSections}=process.env.BTHWANI_CLIENT_TEST_OUTPUT
 ?require(join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/operator/src/ui/navigation-groups.js'))
 :require('./navigation-groups.ts');

test('each workspace belongs to exactly one expected domain',()=>{
 const expected={
  workspace:['overview'],stores:['stores','merchants','content-reviews'],products:['catalog'],orders:['order-monitor'],
  marketing:['marketing-overview','delivery-subscriptions','marketing-campaigns','promotions','content-banners','marketing-results'],
  operations:['dispatch-monitor','captains','fleet','logistics','mobility','global-shopping'],finance:['wallets','payouts','wallet-changes','merchant-wallet-changes','captain-wallet-changes','ledger','captain-pay','captain-payouts','return-payment-evidence'],
  support:['support'],reports:['analytics'],platform:['discovery-categories','geography','policies','appearance','developer','feature-feasibility'],
 };
 assert.ok(JSON.stringify(Object.fromEntries(navigationGroups.map(g=>[g.key,g.items.map(([key])=>key)])))===JSON.stringify(expected),'Unexpected workspace grouping');
 const keys=navigationGroups.flatMap(g=>g.items.map(([key])=>key));
 assert.equal(new Set(keys).size,keys.length);
 for(const [group,sections] of Object.entries(expected))for(const section of sections)assert.equal(operatorGroupFor(section),group);
 assert.equal(operatorGroupFor('unknown-section'),undefined);
});

test('workspace icons refer to the intended domain',()=>{
 const icons=Object.fromEntries(navigationGroups.flatMap(g=>g.items.map(([key,,icon])=>[key,icon])));
 const expected={overview:'overview',stores:'stores',merchants:'merchants','content-reviews':'stores',
  catalog:'catalog','order-monitor':'catalog','marketing-overview':'marketing','delivery-subscriptions':'marketing','marketing-campaigns':'marketing',
  promotions:'catalog','content-banners':'stores','marketing-results':'analytics','dispatch-monitor':'geography',
  captains:'captains',fleet:'captains',logistics:'catalog',mobility:'captains','global-shopping':'catalog',wallets:'wallets',payouts:'wallets','wallet-changes':'wallets','merchant-wallet-changes':'wallets','captain-wallet-changes':'wallets',ledger:'ledger','captain-pay':'ledger','captain-payouts':'wallets',
  'return-payment-evidence':'ledger',support:'support',analytics:'analytics','discovery-categories':'overview',geography:'geography',
  policies:'security',appearance:'stores',developer:'security','feature-feasibility':'analytics'};
 assert.ok(JSON.stringify(icons)===JSON.stringify(expected),'Unexpected workspace icons');
});

test('personal security remains reachable from the profile and absent from workspace navigation',()=>{
 assert.ok(JSON.stringify(personalSections)===JSON.stringify([['security','أمان الحساب','security']]),'Unexpected personal sections');
 assert.equal(operatorGroupFor('security'),undefined);
});
