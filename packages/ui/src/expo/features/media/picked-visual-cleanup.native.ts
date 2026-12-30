import {Directory,File,Paths} from 'expo-file-system';

// Expo 58 writes selected copies under the app cache's ImagePicker directory.
// Never delete a library URI or a file outside that exact directory.
export function cleanPickedVisual(uri:string):void {
 if(!uri.startsWith('file://'))return;
 try{
  const file=new File(uri);
  const picker=new Directory(Paths.cache,'ImagePicker');
  const directory=(value:string)=>value.replace(/\/+$/,'');
  const generated=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.[a-z0-9]{1,10}$/i;
  if(directory(file.parentDirectory.uri)===directory(picker.uri)&&generated.test(file.name)&&file.exists)file.delete();
 }catch{
  // The picker cache can be unavailable during app shutdown.
 }
}
