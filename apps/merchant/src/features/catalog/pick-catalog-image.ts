import * as ImagePicker from 'expo-image-picker';
import {manipulateAsync,SaveFormat} from 'expo-image-manipulator';
import {Platform} from 'react-native';
import {validCatalogBase64} from '@bthwani/api-client';

export async function pickCatalogImage(camera:boolean):Promise<string|null>{
 if(camera){
  const permission=await ImagePicker.requestCameraPermissionsAsync();
  if(!permission.granted)throw new Error('permission');
 }
 const options:ImagePicker.ImagePickerOptions={mediaTypes:['images'],quality:1,allowsEditing:false};
 const result=await (camera?ImagePicker.launchCameraAsync(options):ImagePicker.launchImageLibraryAsync(options));
 if(result.canceled)return null;
 const asset=result.assets[0];
 if(!asset||!asset.width||!asset.height||asset.width*asset.height>100_000_000)throw new Error('image');
 const resize=asset.width>=asset.height?{width:Math.min(1600,asset.width)}:{height:Math.min(1600,asset.height)};
 const output=await manipulateAsync(asset.uri,[{resize}],{format:SaveFormat.JPEG,compress:0.75,base64:true});
 try{
  if(!validCatalogBase64(output.base64))throw new Error('size');
  return output.base64;
 }finally{
  if(Platform.OS!=='web'){
   try{const {File}=await import('expo-file-system');const f=new File(output.uri);if(f.exists)f.delete();}catch{}
  }
 }
}
