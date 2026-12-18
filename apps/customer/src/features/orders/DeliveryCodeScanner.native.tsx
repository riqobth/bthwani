import {useEffect,useRef,useState} from 'react';
import {AppState,View} from 'react-native';
import {CameraView,useCameraPermissions} from 'expo-camera';
import {scannedDeliveryCode} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui-expo/components';

export const deliveryScannerAvailable=true;
export function DeliveryCodeScanner({orderId,onCode,onClose}:{
 orderId:number;onCode:(code:string)=>void;onClose:()=>void;
}){
 const [permission,request]=useCameraPermissions();
 const [active,setActive]=useState(AppState.currentState==='active');
 const [message,setMessage]=useState('');
 const captured=useRef(false);
 const last=useRef('');
 useEffect(()=>{const sub=AppState.addEventListener('change',state=>setActive(state==='active'));return ()=>sub.remove()},[]);
 async function allow(){
  try{if(!(await request()).granted)setMessage('لم يُسمح بالكاميرا. يمكنك إدخال الرمز يدويًا.');}
  catch{setMessage('تعذّر طلب إذن الكاميرا.');}
 }
 return <Stack gap="sm">
  {permission?.granted&&active?<View style={{height:260,overflow:'hidden',borderRadius:12}}>
   <CameraView style={{flex:1}} facing="back" barcodeScannerSettings={{barcodeTypes:['qr']}}
    onBarcodeScanned={event=>{
     if(captured.current||event.data===last.current)return;
     last.current=event.data;
     const code=scannedDeliveryCode(orderId,event.data);
     if(!code){setMessage('الرمز لا يخص هذا الطلب أو لا يمكن قراءته. حاول مجددًا.');return;}
     captured.current=true;onCode(code);
    }} onMountError={()=>setMessage('تعذّر تشغيل الكاميرا. استخدم الإدخال اليدوي.')}/>
  </View>:!permission?.granted?<Button onPress={()=>void allow()}>السماح بالكاميرا</Button>:null}
  {message?<Body role="status" color="warning">{message}</Body>:null}
  <Button variant="ghost" onPress={onClose}>إغلاق الكاميرا</Button>
 </Stack>;
}
