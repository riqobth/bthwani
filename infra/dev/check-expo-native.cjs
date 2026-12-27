// Local Expo config introspection only. No EAS build or cloud changes.
const {spawnSync}=require('node:child_process');
const {readFileSync}=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const root=path.resolve(__dirname,'../..');
const roles=['customer','merchant','captain'];

function checkLaunchAssets(cwd, role) {
 const expo=JSON.parse(readFileSync(path.join(cwd,'app.json'),'utf8')).expo;
 const splash=expo.plugins.find(plugin=>Array.isArray(plugin)&&plugin[0]==='expo-splash-screen')?.[1];
 assert.ok(splash,role+': missing splash configuration');
 for(const [file,size,colorType] of [
  [expo.icon,1024,2],[expo.android?.adaptiveIcon?.foregroundImage,1024,6],[splash.image,512,6],
 ]) {
  assert.ok(file,role+': missing launch asset');
  const png=readFileSync(path.resolve(cwd,file));
  assert.equal(png.subarray(0,8).toString('hex'),'89504e470d0a1a0a',role+': invalid PNG');
  assert.equal(png.readUInt32BE(16),size,role+': launch asset width');
  assert.equal(png.readUInt32BE(20),size,role+': launch asset height');
  assert.equal(png[25],colorType,role+': launch asset color format');
 }
 assert.equal(splash.backgroundColor,expo.android.adaptiveIcon.backgroundColor,role+': launch color mismatch');
}

for(const role of roles){
 const cwd=path.join(root,'apps',role);
 checkLaunchAssets(cwd,role);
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
 const profiles=JSON.parse(readFileSync(path.join(cwd,'eas.json'),'utf8')).build;
 const profile=profiles.development;
 assert.equal(profile.developmentClient,true);
 assert.equal(profile.distribution,'internal');
 assert.equal(profile.android?.buildType,'apk');
 const qualification=profiles.qualification;
 assert.equal(qualification.developmentClient,false);
 assert.equal(qualification.distribution,'internal');
 assert.equal(qualification.environment,'development');
 assert.equal(qualification.android?.buildType,'apk');
 assert.equal(qualification.ios?.simulator,false);
 assert.equal(qualification.autoSubmit,undefined);
 console.log('PASS '+role+' native configuration');
}
