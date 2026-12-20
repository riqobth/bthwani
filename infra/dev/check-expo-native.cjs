// Local Expo config introspection only. No EAS build or cloud changes.
const {spawnSync}=require('node:child_process');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const root=path.resolve(__dirname,'../..');
const roles=['customer','merchant','captain'];

for(const role of roles){
 const cwd=path.join(root,'apps',role);
 const result=spawnSync('pnpm',['exec','expo','config','--type','introspect','--json'],{
  cwd,encoding:'utf8',maxBuffer:16*1024*1024,env:{...process.env,CI:'1',EXPO_NO_TELEMETRY:'1'}
 });
 // Never print introspection output, which may contain a Maps key.
 if(result.status!==0)throw new Error(role+': Expo introspection failed');
 const config=JSON.parse(result.stdout);
 const mods=config._internal?.modResults;
 const permissions=new Set((mods?.android?.manifest?.manifest?.['uses-permission']??[])
  .map(p=>p.$?.['android:name']));
 const info=mods?.ios?.infoPlist;
 assert.ok(info,role+': missing iOS introspection');
 const application=mods?.android?.manifest?.manifest?.application?.[0]?.$;
 assert.equal(application?.['android:supportsRtl'],'true',role+': native RTL support');
 assert.equal(info.ExpoLocalization_forcesRTL,true,role+': Arabic layout');
 assert.deepEqual(info.CFBundleLocalizations,['ar'],role+': supported language');
 assert.equal(config.android?.package,'com.bthwani.'+role+'.dev');
 assert.equal(config.ios?.bundleIdentifier,'com.bthwani.'+role+'.dev');
 for(const permission of ['RECORD_AUDIO','ACCESS_FINE_LOCATION'])
  assert.ok(permissions.has('android.permission.'+permission),role+': missing '+permission);
 const background=permissions.has('android.permission.ACCESS_BACKGROUND_LOCATION');
 assert.equal(background,role==='captain',role+': unexpected background location setting');
 assert.equal((info.UIBackgroundModes??[]).includes('location'),role==='captain');
 assert.ok(info.NSMicrophoneUsageDescription,role+': missing microphone explanation');
 const profile=JSON.parse(readFileSync(path.join(cwd,'eas.json'),'utf8')).build.development;
 assert.equal(profile.developmentClient,true);
 assert.equal(profile.distribution,'internal');
 assert.equal(profile.android?.buildType,'apk');
 if(role==='captain'){
  const linking=spawnSync(path.join(cwd,'node_modules/.bin/expo-modules-autolinking'),
   ['resolve','--platform','android','--json'],{cwd,encoding:'utf8',maxBuffer:16*1024*1024});
  assert.equal(linking.status,0,'Captain Android autolinking failed');
  const crypto=JSON.parse(linking.stdout).modules.find(module=>module.packageName==='expo-crypto');
  assert.ok(crypto?.projects?.[0]?.sourceDir,'Captain Android must autolink expo-crypto');
  const source=path.join(crypto.projects[0].sourceDir,'src/main/java/expo/modules/crypto/CryptoModule.kt');
  assert.match(readFileSync(source,'utf8'),/@ExpoModule\("ExpoCrypto"\)/,'ExpoCrypto native registration');
  assert.match(readFileSync(path.join(crypto.projects[0].sourceDir,'build.gradle'),'utf8'),/v2\s+true/,
   'ExpoCrypto annotation registration must be enabled');
 }
 console.log('PASS '+role+' native configuration');
}
