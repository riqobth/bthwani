import {useEffect,useRef,useState} from 'react';
import {AppState,Platform,View} from 'react-native';
import {CameraView,useCameraPermissions} from 'expo-camera';
import {Body,Button,Stack} from '@bthwani/ui-expo/components';

export const cameraAvailable=Platform.OS==='android'||Platform.OS==='ios';
export function BarcodeCamera({onScan,onClose}:{onScan:(value:string)=>void;onClose:()=>void}){
 const [permission,request]=useCameraPermissions();
 const [active,setActive]=useState(AppState.currentState==='active');
 const [error,setError]=useState('');
 const captured=useRef(false);
 useEffect(()=>{const sub=AppState.addEventListener('change',s=>setActive(s==='active'));return ()=>sub.remove()},[]);
 async function ask(){
  try{const p=await request();if(!p.granted)setError('لم يُسمح بالكاميرا. يمكنك إدخال الرمز يدويًا.');}
  catch{setError('تعذّر فتح الكاميرا.');}
 }
 return <Stack gap="sm">
  {permission?.granted&&active?<View style={{height:260,overflow:'hidden',borderRadius:12}}>
   <CameraView style={{flex:1}} facing="back"
    barcodeScannerSettings={{barcodeTypes:['ean8','ean13','upc_a','itf14']}}
    onBarcodeScanned={event=>{if(captured.current)return;captured.current=true;onScan(event.data)}}
    onMountError={()=>setError('تعذّر تشغيل الكاميرا. استخدم الإدخال اليدوي.')}/>
  </View>:!permission?.granted?<Button onPress={()=>void ask()}>السماح بالكاميرا</Button>:null}
  {error?<Body role="status" color="warning">{error}</Body>:null}
  <Button variant="ghost" onPress={onClose}>إغلاق الكاميرا</Button>
 </Stack>;
}
