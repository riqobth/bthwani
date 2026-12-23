// Local Expo config introspection only. No EAS build or cloud changes.
const {spawnSync}=require('node:child_process');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const root=path.resolve(__dirname,'../..');
const roles=['customer','merchant','captain'];

for(const role of roles){
 const cwd=path.join(root,'apps',role);
 const expoPackage=require.resolve('expo/package.json',{paths:[cwd]});
 const expoCli=path.resolve(path.dirname(expoPackage),JSON.parse(readFileSync(expoPackage,'utf8')).bin.expo);
 const result=spawnSync(process.execPath,[expoCli,'config','--type','introspect','--json'],{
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
 console.log('PASS '+role+' native configuration');
}
