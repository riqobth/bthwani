import {router} from 'expo-router';
import {useCallback} from 'react';
import {ServiceError,type Order} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui-expo/components';
import {DeliveryBoard,partialBoardRead,type Client} from '@bthwani/ui-expo/delivery-board';
import {OrderConversation} from '@bthwani/ui-expo/order-conversation';

export function CustomerConversation({rawID,onLogout}:{rawID:unknown;onLogout:()=>void}){
 const id=typeof rawID==='string'&&/^[1-9][0-9]*$/.test(rawID)?Number(rawID):NaN;
 const load=useCallback(async(client:Client,session:Parameters<Client['customerOrderByID']>[0])=>{
  try{return [await client.customerOrderByID(session,id,true,true)??'missing'] as (Order|'missing'|'unavailable')[]}
  catch(error){
   if(error instanceof ServiceError&&[502,503,504].includes(error.status))return partialBoardRead<Order|'missing'|'unavailable'>(['unavailable'],error);
   throw error;
  }
 },[id]);
 const back=()=>router.replace({pathname:'/',params:{orders:'1'}});
 if(!Number.isSafeInteger(id))return <Stack padding="lg" gap="md"><Body role="alert">رابط المحادثة غير صالح.</Body><Button onPress={back}>العودة إلى طلباتي</Button></Stack>;
 return <DeliveryBoard<Order|'missing'|'unavailable'> enrollmentRole="customer" title="محادثة الطلب"
  subtitle="الرسائل المرتبطة بالطلب." empty="الطلب غير متاح لهذا الحساب." load={load} onLogout={onLogout}
  market={()=> <Button variant="ghost" onPress={back}>العودة إلى طلباتي</Button>}
  render={([order],_send,_busy,_commit,reader)=><Stack gap="md">
   {order==='unavailable'?<Body role="alert">تعذّر تحميل الطلب. حدّث المحاولة.</Body>:
    !order||order==='missing'?<Body>الطلب غير متاح لهذا الحساب.</Body>:<>
     <Body align="right" emphasis="strong">طلب رقم {order.id}</Body>
     <OrderConversation client={reader.client} session={reader.session} orderId={order.id} initialOpen
      canSend={['pending','accepted','ready'].includes(order.status)}/>
    </>}
  </Stack>}/>;
}
