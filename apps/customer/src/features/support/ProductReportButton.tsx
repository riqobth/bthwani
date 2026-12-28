import {router} from 'expo-router';
import {Button} from '@bthwani/ui/components';

export function ProductReportButton({storeId,offerId}:{storeId:number;offerId:number}){
 return <Button compact variant="ghost" onPress={()=>router.push({pathname:'/',params:{supportStore:String(storeId),supportOffer:String(offerId)}})}>
  الإبلاغ عن بيانات المنتج
 </Button>;
}
