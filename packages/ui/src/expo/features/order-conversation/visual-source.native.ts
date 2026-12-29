import {uuid} from 'expo';
import {File,Paths} from 'expo-file-system';
import {AppState} from 'react-native';
import type {ConversationVisual} from './visual-file';

type VisualCache={files:Map<string,File>;generation:number;initialized:boolean};
const runtime=globalThis as typeof globalThis&{__bthwaniVisualCache?:VisualCache};
const cache=runtime.__bthwaniVisualCache??{files:new Map<string,File>(),generation:0,initialized:false};
runtime.__bthwaniVisualCache=cache;
const ownedName=/^bthwani-visual-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|png|mp4)$/i;

function removeFile(file:File){
 try{
  if(file.exists)file.delete();
  cache.files.delete(file.uri);
 }catch{
  // Retain failed deletions for the next background or startup cleanup.
 }
}

function initializeCache(){
 if(cache.initialized)return;
 // Scan only direct children of the app cache. Keep files owned by live previews
 // when this module is reloaded within the same JavaScript runtime.
 for(const entry of Paths.cache.list()){
  if(entry instanceof File&&ownedName.test(entry.name)&&!cache.files.has(entry.uri)){
   if(entry.exists)entry.delete();
  }
 }
 AppState.addEventListener('change',state=>{
  if(state==='active')return;
  cache.generation++;
  for(const file of [...cache.files.values()])removeFile(file);
 });
 cache.initialized=true;
}

// Clear leftovers as soon as the native module loads. Retry before use if the
// cache was temporarily unavailable during startup.
try{initializeCache();}catch{}

export async function visualSource(visual:ConversationVisual):Promise<{uri:string;cleanup:()=>void}>{
 initializeCache();
 if(AppState.currentState==='background'||AppState.currentState==='inactive')throw new Error('visual unavailable');
 const generation=cache.generation;
 const ext=visual.mediaType==='image/jpeg'?'jpg':visual.mediaType==='image/png'?'png':'mp4';
 const file=new File(Paths.cache,`bthwani-visual-${uuid.v4()}.${ext}`);
 file.create();
 cache.files.set(file.uri,file);
 try{
  await file.write(visual.base64,{encoding:'base64'});
  if(generation!==cache.generation)throw new Error('visual unavailable');
 }catch(error){removeFile(file);throw error;}
 // The owning conversation calls cleanup on unmount or session/scope change.
 return {uri:file.uri,cleanup:()=>removeFile(file)};
}
