import {router} from 'expo-router';
import {Button,Row} from '@bthwani/ui-expo/components';

export function CustomerOrderTabs({active,savedCount=0,disabled=false}:{
 active:'orders'|'carts';savedCount?:number;disabled?:boolean;
}){
 return <Row gap="xs">
  <Button flex={1} selected={active==='orders'} disabled={disabled}
   variant={active==='orders'?'tonal':'secondary'}
   onPress={()=>{if(active!=='orders')router.replace({pathname:'/',params:{orders:'1'}})}}>طلباتي</Button>
  <Button flex={1} selected={active==='carts'} disabled={disabled}
   variant={active==='carts'?'tonal':'secondary'}
   onPress={()=>{if(active!=='carts')router.replace({pathname:'/',params:{cart:'1',from:'orders'}})}}>
   {savedCount>0?`سلاتي (${savedCount})`:'سلاتي'}
  </Button>
 </Row>;
}
