import {router} from 'expo-router';
import {Banner,Button,Row} from '@bthwani/ui/components';

export type ItemRemovalOutcome={state:'accepted'|'rejected';orderId:number;storeId:number};

export function ItemRemovalHelp({orderId,storeId}:{orderId:number;storeId:number}){
 return <Row gap="sm" flexWrap="wrap">
  <Button variant="secondary" onPress={()=>router.push({pathname:'/store/[id]',params:{id:String(storeId),from:'orders'}})}>
   تصفح المتجر لطلب بديل
  </Button>
  <Button variant="ghost" onPress={()=>router.push({pathname:'/',params:{supportOrder:String(orderId)}})}>
   التواصل مع دعم الطلب
  </Button>
 </Row>;
}

export function ItemRemovalNotice({outcome}:{outcome:ItemRemovalOutcome}){
 return <>
  <Banner tone="success" role="status">{outcome.state==='accepted'?'تم قبول تعديل الطلب.':'تم رفض تعديل الطلب وبقيت الأصناف كما هي.'}</Banner>
  {outcome.state==='rejected'?<ItemRemovalHelp orderId={outcome.orderId} storeId={outcome.storeId}/>:null}
 </>;
}
