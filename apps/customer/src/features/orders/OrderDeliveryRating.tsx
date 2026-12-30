import {useEffect,useRef,useState} from 'react';
import {isDefiniteWriteRejection,type productClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Row,Stack} from '@bthwani/ui/components';

type Client=ReturnType<typeof productClient>;
type Rating=Awaited<ReturnType<Client['orderDeliveryRating']>>;
type Intent={score:number;revision?:string};
export function OrderDeliveryRating({client,session,id}:{client:Client;session:Session;id:number}){
 const [rating,setRating]=useState<Rating>(),[selected,setSelected]=useState<number>();
 const [editing,setEditing]=useState(false),[intent,setIntent]=useState<Intent>(),[busy,setBusy]=useState(false);
 const [error,setError]=useState(''),[version,setVersion]=useState(0);
 const writing=useRef(false);
 useEffect(()=>{
  void version;let live=true;setRating(undefined);
  void client.orderDeliveryRating(session,id).then(v=>{if(live)setRating(v)}).catch(()=>{
   if(live)setError('تعذّر تحميل تقييم التوصيل.')
  });
  return ()=>{live=false};
 },[client,session,id,version]);
 async function save(){
  const command=intent??(selected?{score:selected,...(rating?.revision?{revision:rating.revision}:{})}:undefined);
  if(!command||writing.current)return;
  writing.current=true;setBusy(true);setIntent(command);setError('');
  try{
   setRating(await client.orderDeliveryRating(session,id,command));
   setIntent(undefined);setSelected(undefined);setEditing(false);
  }catch(e){
   if(isDefiniteWriteRejection(e)){
    setIntent(undefined);setSelected(undefined);setEditing(false);setVersion(v=>v+1);
    setError('تعذّر حفظ التقييم. راجع البيانات الحالية.');
   }else setError('لم يتأكد الحفظ. أعد محاولة التقييم نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 if(rating&&!rating.eligible)return null;
 return <Card testID="order-delivery-rating" gap="sm">
  <Body emphasis="strong">تقييم التوصيل</Body>
  {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  {!rating?<Button variant="secondary" onPress={()=>{setError('');setVersion(v=>v+1)}}>إعادة تحميل تقييم التوصيل</Button>:
   rating.score!==null&&!editing?<Stack gap="xs">
    <Body color="muted">{`تقييمك ${rating.score} من 5`}</Body>
    <Button variant="secondary" onPress={()=>{setSelected(rating.score??undefined);setEditing(true)}}>تعديل تقييم التوصيل</Button>
   </Stack>:<>
    <Row gap="xs" flexWrap="wrap">{[1,2,3,4,5].map(n=><Button key={n} selected={selected===n} disabled={!!intent||busy}
     variant={selected===n?'primary':'secondary'} onPress={()=>setSelected(n)}>{n} من 5</Button>)}</Row>
    <Button disabled={!selected||selected===rating.score||busy} onPress={()=>void save()}>{intent?'إعادة محاولة تقييم التوصيل':'حفظ تقييم التوصيل'}</Button>
    {editing&&!intent?<Button variant="ghost" onPress={()=>{setEditing(false);setSelected(undefined)}}>إلغاء</Button>:null}
   </>}
 </Card>;
}
