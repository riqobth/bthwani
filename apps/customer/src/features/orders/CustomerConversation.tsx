import {router} from 'expo-router';
import {useCallback} from 'react';
import {ServiceError,type Order} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,EmptyState,Row,Stack} from '@bthwani/ui/components';
import {DeliveryBoard,partialBoardRead,type Client} from '@bthwani/ui/delivery-board';
import {OrderConversation} from '@bthwani/ui/order-conversation';

export function CustomerConversation({rawID,onLogout,fromNotifications=false}:{rawID:unknown;onLogout:()=>void;fromNotifications?:boolean}){
 const id=typeof rawID==='string'&&/^[1-9][0-9]*$/.test(rawID)?Number(rawID):Number.NaN;
 const load=useCallback(async(client:Client,session:Parameters<Client['customerOrderByID']>[0])=>{
  try{return [await client.customerOrderByID(session,id,true,true)??'missing'] as (Order|'missing'|'unavailable')[]}
  catch(error){
   if(error instanceof ServiceError&&[502,503,504].includes(error.status))return partialBoardRead<Order|'missing'|'unavailable'>(['unavailable'],error);
   throw error;
  }
 },[id]);
 const back=()=>router.replace({pathname:'/',params:fromNotifications?{account:'1',accountSection:'offerAlerts'}:{orders:'1'}});
 if(!Number.isSafeInteger(id))return <Card padding="lg" gap="md"><Banner tone="warning" role="alert">رابط المحادثة غير صالح.</Banner><Button onPress={back}>{fromNotifications?'العودة إلى الإشعارات':'العودة إلى طلباتي'}</Button></Card>;
 return <DeliveryBoard<Order|'missing'|'unavailable'> enrollmentRole="customer" title="محادثة الطلب"
  subtitle="الرسائل المرتبطة بالطلب." empty="الطلب غير متاح لهذا الحساب." load={load} onLogout={onLogout}
  renderWorkspace={()=> <Button variant="ghost" onPress={back}>{fromNotifications?'العودة إلى الإشعارات':'العودة إلى طلباتي'}</Button>}
  render={([order],_send,_busy,_commit,reader)=><Stack gap="md">
   {order==='unavailable'?<Banner tone="warning" role="alert">تعذّر تحميل الطلب. حدّث المحاولة.</Banner>:
    !order||order==='missing'?<EmptyState title="الطلب غير متاح لهذا الحساب."/>:<Card padding="lg" gap="md">
     <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="xs">
      <Body emphasis="strong">طلب رقم {order.id}</Body>
      <Badge tone={['pending','accepted','ready'].includes(order.status)?'accent':'neutral'}>
       {['pending','accepted','ready'].includes(order.status)?'المحادثة مفتوحة':'مكتمل / مغلق'}
      </Badge>
     </Row>
     <OrderConversation client={reader.client} session={reader.session} orderId={order.id} initialOpen
      canSend={['pending','accepted','ready'].includes(order.status)}/>
    </Card>}
  </Stack>}/>;
}
