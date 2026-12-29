import {useState} from 'react';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui/components';
import type {reviewCart} from '../cart/cart';

export function BlockedStoreCart({review,fixedItems=false,busy,locked,onRemove,onClear}:{
 review:ReturnType<typeof reviewCart>;fixedItems?:boolean;busy:boolean;locked:boolean;
 onRemove:(id:number)=>void;onClear:()=>void;
}){
 const [confirmClear,setConfirmClear]=useState(false);
 return <Stack gap="sm">
  <SectionTitle>{fixedItems?'أصناف المسودة':'سلة المتجر'}</SectionTitle>
  {review.lines.map(line=><Stack key={line.itemId} gap="xs">
   <Body>{line.expected.title} × {line.raw} {line.expected.unit}</Body>
   {fixedItems?null:<Button compact variant="ghost" disabled={busy||locked} onPress={()=>onRemove(line.itemId)}>إزالة العرض من السلة</Button>}
  </Stack>)}
  {fixedItems?null:confirmClear?<Stack gap="xs">
   <Body color="danger">سيؤدي إفراغ السلة إلى إزالة جميع الأصناف المختارة لهذا المتجر.</Body>
   <Button variant="danger" disabled={busy||locked} onPress={()=>{setConfirmClear(false);onClear()}}>تأكيد إفراغ السلة</Button>
   <Button disabled={busy} onPress={()=>setConfirmClear(false)}>رجوع</Button>
  </Stack>:<Button variant="ghost" disabled={busy||locked} onPress={()=>setConfirmClear(true)}>إفراغ سلة هذا المتجر</Button>}
 </Stack>;
}
