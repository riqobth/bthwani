import {storePolicyRevisions,type StorePage,type StorePolicyRevisions,type productClient} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';
import {StorePageContent,storePageLabels} from '@bthwani/ui/store-page-content';
import {useEffect,useRef,useState} from 'react';

type Client=ReturnType<typeof productClient>;
type PolicyKind=keyof StorePolicyRevisions;
type State={key:string;pages:StorePage[];changed:PolicyKind[];acknowledged:boolean}|{key:string;failed:true};

// A new read after an attempt detects changed publications before another confirmation.
export function useStorePolicyReview(api:Client|undefined,storeId:number,owner:string|undefined,busy:boolean){
 const [state,setState]=useState<State>();
 const [attempt,setAttempt]=useState(0);
 const [refresh,setRefresh]=useState(0);
 const wasBusy=useRef(busy);
 const previous=useRef<{key:string;revisions:StorePolicyRevisions}|undefined>(undefined);
 const [loading,setLoading]=useState(false);
 const enabled=!!owner&&Number.isSafeInteger(storeId)&&storeId>0;
 const key=JSON.stringify([owner,storeId]);
 useEffect(()=>{
  if(wasBusy.current&&!busy)setRefresh(n=>n+1);
  wasBusy.current=busy;
 },[busy]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt and refresh request a new policy read.
 useEffect(()=>{
  if(!enabled||!api)return;
  setLoading(true);
  let live=true;
  const requestKey=key;
  void api.publicStorePages(storeId).then(all=>{
   if(!live)return;
   const pages=all.filter(p=>p.kind!=='about'&&p.kind!=='faq');
   const revisions=storePolicyRevisions(pages);
   const prior=previous.current;
   const changed:PolicyKind[]=prior&&prior.key===requestKey?
    (Object.keys(revisions) as PolicyKind[]).filter(k=>revisions[k]!==prior.revisions[k]):[];
   previous.current={key:requestKey,revisions};
   setState(old=>({key:requestKey,pages,changed:changed.length?changed:
     old&&old.key===requestKey&&'pages' in old&&!old.acknowledged?old.changed:[],
    acknowledged:changed.length===0&&!!old&&old.key===requestKey&&'pages' in old&&old.acknowledged}));
  },()=>{if(live)setState({key:requestKey,failed:true})}).finally(()=>{if(live)setLoading(false)});
  return ()=>{live=false};
 },[api,storeId,enabled,key,attempt,refresh]);
 const current=enabled&&state?.key===key?state:undefined;
 const ready=!loading&&!!current&&'pages' in current&&(!current.changed.length||current.acknowledged);
 const revisions=current&&'pages' in current?storePolicyRevisions(current.pages):undefined;
 return {current,ready,revisions,retry:()=>{setState(undefined);setAttempt(n=>n+1)},
  acknowledge:()=>setState(old=>old&&'pages' in old?{...old,acknowledged:true}:old)};
}

export function StorePolicyReview({review}:{review:ReturnType<typeof useStorePolicyReview>}){
 const [open,setOpen]=useState<string>();
 const state=review.current;
 if(!state)return <Body role="status" color="muted">جارٍ تحميل شروط المتجر قبل التأكيد.</Body>;
 if('failed' in state)return <Stack gap="xs">
  <Body role="alert" color="warning">تعذّر تحميل شروط المتجر. أعد المحاولة قبل التأكيد.</Body>
  <Button variant="secondary" onPress={review.retry}>إعادة تحميل الشروط</Button>
 </Stack>;
 return <Stack gap="sm">
  {state.changed.length>0&&!state.acknowledged?<Body role="alert" color="warning">
   تغيّرت منذ المراجعة السابقة · {state.changed.map(k=>storePageLabels[k]+(state.pages.some(p=>p.kind===k)?'':' (سُحبت)')).join('، ')}. راجع النسخ الحالية قبل التأكيد.
  </Body>:null}
  {state.pages.length>0?<>
   <Body emphasis="strong">شروط المتجر المطبقة على الطلب</Body>
   <Body color="muted">يمكنك قراءة النصوص المنشورة قبل تأكيد الطلب. تُحفظ هذه النسخ في الإيصال.</Body>
   {state.pages.map(page=><Stack key={page.kind} gap="xs">
    <Button variant="secondary" expanded={open===page.kind} onPress={()=>setOpen(open===page.kind?undefined:page.kind)}>{storePageLabels[page.kind]}</Button>
    {open===page.kind?<StorePageContent page={page}/>:null}
   </Stack>)}
  </>:null}
  {state.changed.length>0&&!state.acknowledged?<Button variant="primary" onPress={review.acknowledge}>راجعت الشروط المحدّثة</Button>:null}
 </Stack>;
}
