import * as ImagePicker from 'expo-image-picker';
import {File} from 'expo-file-system';
import {cleanPickedVisual} from './picked-visual-cleanup';

export type ConversationVisual={mediaType:'image/jpeg'|'image/png'|'video/mp4';base64:string};
const maxVisualBytes=1048576;

function visualType(base64:string):ConversationVisual['mediaType']|undefined {
 try {
  const head=atob(base64.slice(0,24));
  if(head.charCodeAt(0)===0xff&&head.charCodeAt(1)===0xd8&&head.charCodeAt(2)===0xff)return 'image/jpeg';
  if(head.startsWith('\x89PNG\r\n\x1a\n'))return 'image/png';
  if(head.slice(4,8)==='ftyp')return 'video/mp4';
 } catch {}
 return undefined;
}

function readWebFile(file:Blob):Promise<string>{
 return new Promise((resolve,reject)=>{
  const reader=new FileReader();
  reader.onload=()=>typeof reader.result==='string'?resolve(reader.result.split(',')[1]??''):reject(new Error('visual'));
  reader.onerror=()=>reject(new Error('visual'));
  reader.onabort=()=>reject(new Error('visual'));
  reader.readAsDataURL(file);
 });
}

// The system picker grants access to the selected item only. Selection never sends it.
async function pickVisual(imagesOnly:boolean):Promise<ConversationVisual|null>{
 const result=await ImagePicker.launchImageLibraryAsync({
  mediaTypes:imagesOnly?['images']:['images','videos'],allowsMultipleSelection:false,allowsEditing:false,exif:false,base64:false,quality:0.35
 });
 if(result.canceled)return null;
 const asset=result.assets[0];
 if(!asset)throw new Error('visual size');
 try {
  if(asset.fileSize!==undefined&&(asset.fileSize<12||asset.fileSize>maxVisualBytes))throw new Error('visual size');
  let base64:string;
  if(asset.file){
   if(asset.file.size<12||asset.file.size>maxVisualBytes)throw new Error('visual size');
   base64=await readWebFile(asset.file);
  }else{
   const file=new File(asset.uri);
   if(!file.exists||file.size<12||file.size>maxVisualBytes)throw new Error('visual size');
   base64=await file.base64();
  }
  if(!base64||base64.length>4*Math.ceil(maxVisualBytes/3))throw new Error('visual size');
  const mediaType=visualType(base64);
  const normalizedMime=asset.mimeType==='image/jpg'?'image/jpeg':asset.mimeType;
  if(!mediaType||(normalizedMime&&normalizedMime!==mediaType)||
   (asset.type==='video'&&mediaType!=='video/mp4')||(asset.type==='image'&&mediaType==='video/mp4'))throw new Error('visual format');
  return {mediaType,base64};
 } finally {
  if(!asset.file)cleanPickedVisual(asset.uri);
 }
}

export function pickConversationVisual(){return pickVisual(false)}
export type ReviewImage={mediaType:'image/jpeg'|'image/png';base64:string};
export async function pickReviewImage():Promise<ReviewImage|null>{
 const visual=await pickVisual(true);
 if(visual?.mediaType==='video/mp4')throw new Error('image format');
 return visual?{mediaType:visual.mediaType,base64:visual.base64}:null;
}
