import {useState} from 'react';
import {Linking} from 'react-native';
import {StoreInquiry} from '@bthwani/ui/store-inquiry';
import {Body,Button,Row,Stack} from '@bthwani/ui/components';
import type {productClient,Session} from '@bthwani/api-client';
import {router} from 'expo-router';
import type {PublishedBusinessContact} from './useStoreBusinessContact';
import {businessContactUrl} from './business-contact-url';

export function StoreBusinessContact({contact,api,session,storeId,initialInquiryOpen=false}:{
 contact:PublishedBusinessContact;api:ReturnType<typeof productClient>;session?:Session;storeId:number;initialInquiryOpen?:boolean;
}){
 const [failed,setFailed]=useState(false);
 const phone=businessContactUrl('phone',contact.phone);
 const whatsapp=businessContactUrl('whatsapp',contact.whatsapp);
 function open(url:string){
  setFailed(false);
  void Linking.openURL(url).catch(()=>setFailed(true));
 }
 return <Stack gap="sm">
  {contact.contactOnly?<Body emphasis="strong">متجر للتواصل فقط</Body>:null}
  <StoreInquiry client={api} session={session} storeId={storeId} iconOnly initialOpen={initialInquiryOpen}
   onSignIn={()=>router.push({pathname:'/',params:{account:'1'}})}/>
  {phone||whatsapp?<Row gap="sm" flexWrap="wrap">
   {phone?<Button variant="secondary" onPress={()=>open(phone)}>اتصال بالمتجر · {contact.phone}</Button>:null}
   {whatsapp?<Button variant="secondary" onPress={()=>open(whatsapp)}>واتساب المتجر · {contact.whatsapp}</Button>:null}
  </Row>:null}
  {failed?<Body role="alert" color="warning">تعذّر فتح وسيلة التواصل. يمكنك استخدام الرقم المنشور أعلاه.</Body>:null}
 </Stack>;
}
