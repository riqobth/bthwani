import {useEffect,useRef,useState} from 'react';
import {isDefiniteWriteRejection,type productClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Row,Stack} from '@bthwani/ui/components';

type Client=ReturnType<typeof productClient>;
type Page=Awaited<ReturnType<Client['orderProductRatings']>>;
type Intent={productId:number;score:number;revision?:string};

export function OrderProductRatings({client,session,id}:{client:Client;session:Session;id:number}){
 const [page,setPage]=useState<Page>(),[active,setActive]=useState<number>(),[selected,setSelected]=useState<number>();
 const [intent,setIntent]=useState<Intent>(),[error,setError]=useState(''),[version,setVersion]=useState(0),[busy,setBusy]=useState(false);
 const writing=useRef(false);
 useEffect(()=>{
  void version;let live=true;setPage(undefined);
  void client.orderProductRatings(session,id).then(v=>{if(live)setPage(v)}).catch(()=>{if(live)setError('تعذّر تحميل تقييمات المنتجات.')});
  return ()=>{live=false};
 },[client,session,id,version]);
 async function save(){
  const item=page?.items.find(v=>v.productId===active);
  const command=intent??(item&&selected?{productId:item.productId,score:selected,...(item.revision?{revision:item.revision}:{})}:undefined);
  if(!command||writing.current)return;
  writing.current=true;setBusy(true);setIntent(command);setError('');
  try{
   setPage(await client.orderProductRatings(session,id,command));
   setIntent(undefined);setActive(undefined);setSelected(undefined);
  }catch(e){
   if(isDefiniteWriteRejection(e)){
    setIntent(undefined);setActive(undefined);setSelected(undefined);
    setError('تعذّر حفظ التقييم. راجع البيانات الحالية.');setVersion(n=>n+1);
   }else setError('لم يتأكد الحفظ. أعد محاولة التقييم نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 if(page&&!page.items.length)return null;
 return <Card testID="order-product-ratings" gap="sm">
  <Body emphasis="strong">تقييم المنتجات</Body>
  {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  {!page?<Button variant="secondary" onPress={()=>{setError('');setVersion(n=>n+1)}}>إعادة تحميل تقييمات المنتجات</Button>:
   page.items.map(item=><Stack key={item.productId} gap="xs">
    <Body emphasis="strong">{item.title}</Body>
    {active===item.productId?<>
     <Row gap="xs" flexWrap="wrap">{[1,2,3,4,5].map(n=><Button key={n} selected={selected===n} disabled={!!intent||busy} variant={selected===n?'primary':'secondary'} onPress={()=>setSelected(n)}>{n} من 5</Button>)}</Row>
     <Button disabled={!selected||selected===item.score||busy} onPress={()=>void save()}>{intent?'إعادة محاولة التقييم نفسه':'حفظ تقييم المنتج'}</Button>
     {!intent?<Button variant="ghost" onPress={()=>{setActive(undefined);setSelected(undefined)}}>إلغاء</Button>:null}
    </>:<>
     {item.score?<Body color="muted">{'تقييمك '+item.score+' من 5'}</Body>:null}
     <Button compact variant="secondary" disabled={active!==undefined||busy} onPress={()=>{setActive(item.productId);setSelected(item.score??undefined);setError('')}}>
      {item.score?'تعديل تقييم المنتج':'تقييم المنتج'}
     </Button>
    </>}
   </Stack>)}
 </Card>;
}
