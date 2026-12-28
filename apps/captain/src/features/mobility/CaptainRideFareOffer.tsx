import {useState} from 'react';
import {formatMoney,moneyInputText,parseMoneyInput,type CaptainRideOffer} from '@bthwani/api-client';
import {Body,Button,Field,Stack} from '@bthwani/ui/components';
import type {Commit} from '@bthwani/ui/delivery-board';
import type {VehicleAssignmentBinding} from '../fleet/AssignmentBinding';

export function CaptainRideFareOffer({ride,busy,ready,binding,commit,refresh}:{
 ride:CaptainRideOffer;busy:boolean;ready:boolean;binding?:VehicleAssignmentBinding;commit:Commit;refresh:()=>void;
}){
 const [amount,setAmount]=useState(()=>moneyInputText(ride.offerEstimateMinor,ride.offerCurrency)??'');
 const minor=parseMoneyInput(amount,ride.offerCurrency);
 if(ride.myOffer)return <Stack gap="xs">
  <Body>عرضك {formatMoney(ride.myOffer.amountMinor,ride.myOffer.currency)}</Body>
  <Body color="muted">ينتهي العرض {new Date(ride.myOffer.expiresAt).toLocaleString('ar')}</Body>
 </Stack>;
 return <Stack gap="xs">
  <Body color="muted">التقدير {formatMoney(ride.offerEstimateMinor,ride.offerCurrency)} · سقف العرض {formatMoney(ride.offerCeilingMinor,ride.offerCurrency)}</Body>
  <Field label="أجرتك المقترحة" value={amount} onChangeText={setAmount} keyboardType="decimal-pad" disabled={busy}/>
  <Body color="muted">يمكنك تقديم عرض واحد صالح لدقيقتين. يختار الراكب العرض.</Body>
  <Button disabled={busy||!ready||minor===null||minor<1||minor>ride.offerCeilingMinor} onPress={()=>{
   if(minor===null||minor<1||minor>ride.offerCeilingMinor||!ready)return;
   commit(async (client,session)=>{
    const offer=await client.submitCaptainRideOffer(session,ride.id,ride.revision,minor,binding)
      .catch((error:unknown)=>{refresh();throw error;});
    return `تم إرسال عرض الرحلة #${offer.rideId}.`;
   },'تغيّرت أهلية الرحلة أو المركبة. حدّث القائمة وراجع العرض.');
  }}>إرسال عرض الأجرة</Button>
 </Stack>;
}
