import {useEffect,useState} from 'react';
import type {ActiveServiceArea,CustomerAddress,ShoppingDestinationInput} from '@bthwani/api-client';
import {AddressLocation} from '@bthwani/ui-expo/address-location';
import {Body,Button,Field,Row,Stack} from '@bthwani/ui-expo/components';

export function ShoppingDestinationPicker({addresses,areas,value,onChange,disabled}:{
 addresses:CustomerAddress[];areas:ActiveServiceArea[];value?:ShoppingDestinationInput;
 onChange:(value:ShoppingDestinationInput|undefined)=>void;disabled:boolean;
}){
 const [manual,setManual]=useState(false),[choosing,setChoosing]=useState(false);
 const [area,setArea]=useState<number>();
 const [street,setStreet]=useState('');
 const [recipient,setRecipient]=useState('');
 const eligible=addresses.filter(a=>a.serviceAreaActive&&areas.some(s=>s.serviceAreaId===a.serviceAreaId));
 const saved=value?.kind==='saved'?eligible.find(a=>a.id===value.addressId&&a.revision===value.addressRevision):undefined;
 useEffect(()=>{
  if(value?.kind==='saved'&&!saved&&!disabled){setChoosing(true);onChange(undefined);return}
  if(value||manual||choosing||disabled)return;
  const preferred=addresses.find(a=>a.isDefault&&a.serviceAreaActive&&areas.some(s=>s.serviceAreaId===a.serviceAreaId));
  if(preferred)onChange({kind:'saved',addressId:preferred.id,addressRevision:preferred.revision});
 },[addresses,areas,value,saved,manual,choosing,disabled,onChange]);
 function update(areaId:number|undefined,address:string,name:string){
  const cleanAddress=address.trim(),cleanName=name.trim();
  onChange(areaId!==undefined&&cleanAddress&&cleanName?{kind:'manual',serviceAreaId:areaId,address:cleanAddress,recipientName:cleanName}:undefined);
 }
 return <Stack gap="sm">
  <Body emphasis="strong">عنوان التسليم</Body>
  {value&&!choosing&&!manual&&(saved||value.kind==='manual')?<Stack gap="xs" alignItems="flex-start">
   <Body color="muted">{saved?saved.label+' · '+saved.serviceAreaName+' · '+saved.address:
    value.kind==='manual'?value.address:''}</Body>
   <Button compact touchTarget variant="ghost" disabled={disabled}
    onPress={()=>{setChoosing(true);setManual(false);onChange(undefined)}}>تغيير العنوان</Button>
  </Stack>:<>
  <Row gap="xs" flexWrap="wrap">
   {eligible.map(a=><Button key={a.id} compact disabled={disabled} selected={!manual&&value?.kind==='saved'&&value.addressId===a.id}
    variant={!manual&&value?.kind==='saved'&&value.addressId===a.id?'tonal':'secondary'}
    onPress={()=>{setManual(false);setChoosing(false);onChange({kind:'saved',addressId:a.id,addressRevision:a.revision})}}>
    {a.label+' · '+a.serviceAreaName+' · '+a.address}
   </Button>)}
   <Button compact disabled={disabled} selected={manual} variant={manual?'tonal':'secondary'}
    onPress={()=>{setManual(true);setChoosing(true);update(area,street,recipient)}}>عنوان لمرة واحدة</Button>
  </Row>
  {manual?<Stack gap="sm">
   <Row gap="xs" flexWrap="wrap">
    {areas.map(a=><Button key={a.serviceAreaId} compact disabled={disabled} selected={area===a.serviceAreaId}
     variant={area===a.serviceAreaId?'tonal':'secondary'} onPress={()=>{
      if(area!==a.serviceAreaId){setStreet('');update(a.serviceAreaId,'',recipient);setArea(a.serviceAreaId)}
     }}>{a.cityName+' — '+a.serviceAreaName}</Button>)}
   </Row>
   <Field label="اسم المستلم" value={recipient} maxLength={100} disabled={disabled} onChangeText={v=>{setRecipient(v);update(area,street,v)}}/>
   <Field label="عنوان التوصيل" value={street} maxLength={240} disabled={disabled||area===undefined}
    onChangeText={v=>{setStreet(v);update(area,v,recipient)}}/>
   {area!==undefined?<AddressLocation key={area} disabled={disabled} expectedCity={areas.find(a=>a.serviceAreaId===area)?.cityName}
    onApply={v=>{setStreet(v);update(area,v,recipient)}}/>:null}
  </Stack>:null}
  </>}
 </Stack>;
}
