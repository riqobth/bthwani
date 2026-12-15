import { Button, H3, Paragraph, YStack } from 'tamagui';
import type { StockDetail } from '@bthwani/api-client';

const kinds={opening:'رصيد افتتاحي',recount:'جرد الكمية',unit_recount:'جرد بوحدة جديدة',reserve:'حجز',release:'تحرير',consume:'استهلاك'};
const states={held:'محجوز',released:'محرر',consumed:'مستهلك'};
export function StockDetailPanel({detail,busy,onReload,onClose}:{detail:StockDetail;busy:boolean;onReload:()=>void;onClose:()=>void}){
 return <YStack gap="2" p="3" borderWidth={1} borderColor="border-color" rounded="4">
  <H3 text="right">تفاصيل المخزون</H3>
  <Paragraph text="right">المتاح: {detail.availableQty} · المحجوز: {detail.heldQty} · {detail.unit}</Paragraph>
  <Paragraph text="right">هذه قراءة للرصيد المتاح والالتزامات المسجلة، وليست جردًا فعليًا للمستودع.</Paragraph>
  <Button disabled={busy} onPress={onReload}>تحديث تفاصيل المخزون</Button>
  <Paragraph text="right">أحدث الحجوزات</Paragraph>
  {detail.recentReservations.length===0?<Paragraph text="right">لا توجد حجوزات مسجلة.</Paragraph>:detail.recentReservations.map(r=>
   <Paragraph key={r.orderId} text="right">طلب {r.orderId} · {states[r.state]} · {r.quantity} {r.unit}{r.origin==='legacy_snapshot'?' · التزام سابق':''}</Paragraph>)}
  {detail.moreReservations?<Paragraph text="right">نعرض أحدث 20 حجزًا فقط.</Paragraph>:null}
  <Paragraph text="right">أحدث حركات المخزون</Paragraph>
  {detail.recentMovements.map(m=><Paragraph key={m.id} text="right">
   {kinds[m.kind]} · {m.kind==='unit_recount'?'السابق: '+m.availableBefore+' '+m.previousUnit+' · الحالي: '+m.availableAfter+' '+m.unit:(m.availableBefore===null?'':m.availableBefore+' ← ')+m.availableAfter+' '+m.unit}{m.orderId===null?'':' · طلب '+m.orderId}{m.origin==='legacy_baseline'?' · رصيد عند الترحيل':''}
  </Paragraph>)}
  {detail.moreMovements?<Paragraph text="right">نعرض أحدث 20 حركة فقط.</Paragraph>:null}
  <Button disabled={busy} onPress={onClose}>إغلاق تفاصيل المخزون</Button>
 </YStack>
}
