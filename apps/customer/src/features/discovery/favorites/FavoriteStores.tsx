import {useEffect,useRef,useState} from 'react';
import type {Session,FavoriteStorePage} from '@bthwani/api-client';
import Feather from '@expo/vector-icons/Feather';
import {Pressable} from 'react-native';
import {Banner,Body,Button,Card,EmptyState,SkeletonCard,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import type { ProductClient as Client } from '@bthwani/api-client';

type FavoritePageRead={key:string;saved:Set<number>|null};

export function useDiscoveryFavoritePage(client:Client,session:Session|undefined,scope:string|undefined,storeIds:string,onChanged:()=>void){
 const [read,setRead]=useState<FavoritePageRead>();
 const [revision,setRevision]=useState(0);
 const [writeFailure,setWriteFailure]=useState<{scope:string|undefined;session:Session}>();
 const [pending,setPending]=useState<ReadonlySet<string>>(()=>new Set());
 const writes=useRef(new Set<string>());
 const key=scope&&session&&storeIds?`${scope}:${storeIds}:${revision}`:undefined;
 const current=read?.key===key?read:undefined;
 useEffect(()=>{
  if(!key||!session)return;
  let active=true;
  void client.favoriteStorePageStatus(session,storeIds.split(',').map(Number)).then(
   saved=>{if(active)setRead({key,saved})},
   ()=>{if(active)setRead({key,saved:null})},
  );
  return ()=>{active=false};
 },[client,key,session,storeIds]);

 const retry=()=>{setWriteFailure(undefined);setRevision(v=>v+1)};
 async function toggle(id:number){
  if(!key||!session||!current?.saved)return;
  const writeKey=`${scope}:${id}`;
  if(writes.current.has(writeKey))return;
  writes.current.add(writeKey);
  setPending(value=>new Set([...value,writeKey]));
  try{
   await client.setFavoriteStore(session,id,!current.saved.has(id));
   retry();
  }catch{
   setWriteFailure({scope,session});
   setRead(value=>value?.key===key?{key,saved:null}:value);
  }finally{
   onChanged();
   writes.current.delete(writeKey);
   setPending(value=>new Set([...value].filter(item=>item!==writeKey)));
  }
 }
 return {saved:current?.saved,failed:current?.saved===null||!!(writeFailure&&writeFailure.scope===scope&&writeFailure.session===session),retry,toggle,isPending:(id:number)=>pending.has(`${scope}:${id}`)};
}

export function FavoriteButton({client,session,id,compact=false,hero=false,onSignIn}:{client:Client;session:Session|undefined;id:number;compact?:boolean;hero?:boolean;onSignIn:()=>void}){
 const theme=useDesignTheme();
 const [saved,setSaved]=useState<boolean>();
 const [error,setError]=useState('');
 const [busy,setBusy]=useState(false);
 const [version,setVersion]=useState(0);
 const writing=useRef(false);
 // biome-ignore lint/correctness/useExhaustiveDependencies: version requests a fresh read.
 useEffect(()=>{
  let live=true;setSaved(undefined);setError('');
  if(!session)return;
  void client.favoriteStore(session,id).then(r=>{if(live)setSaved(r.saved)})
   .catch(()=>{if(live)setError('تعذّر قراءة حالة المفضلة.')});
  return ()=>{live=false};
 },[client,session,id,version]);
 async function change(){
  if(!session){onSignIn();return}
  if(writing.current||saved===undefined)return;
  writing.current=true;setBusy(true);setError('');
  try{const result=await client.setFavoriteStore(session,id,!saved);setSaved(result.saved);}
  catch{setSaved(undefined);setError('لم يتأكد التغيير. حدّث الحالة للتحقق.')}
  finally{writing.current=false;setBusy(false)}
 }
 return <Stack gap="xs">
  {!session||saved!==undefined?(compact?<Pressable accessibilityRole="button" accessibilityLabel={saved?'إزالة من المفضلة':'حفظ في المفضلة'}
   accessibilityState={{selected:saved,disabled:busy}} disabled={busy} onPress={()=>void change()}
   style={{width:hero?38:44,height:hero?38:44,borderRadius:hero?999:12,backgroundColor:hero?(saved?theme.storeAccent:theme.onBrandOverlay):theme.tint,alignItems:'center',justifyContent:'center'}}>
   <Feather name="heart" size={hero?18:22} color={hero?theme.onBrand:saved?theme.action:theme.accent}/>
  </Pressable>:<Button variant="secondary" selected={saved??false} disabled={busy} onPress={()=>void change()}>{saved?'إزالة من المفضلة':'حفظ في المفضلة'}</Button>):null}
  {error?<Banner tone="warning">{error}</Banner>:null}
  {error?<Button onPress={()=>setVersion(v=>v+1)}>تحديث المفضلة</Button>:null}
 </Stack>;
}
export function FavoriteStores({client,session,onOpen,initialOpen=false}:{client:Client;session:Session;onOpen:(id:number)=>void;initialOpen?:boolean}){
 const [open,setOpen]=useState(initialOpen);
 const [page,setPage]=useState<FavoriteStorePage>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [error,setError]=useState('');
 // biome-ignore lint/correctness/useExhaustiveDependencies: version requests a fresh read.
 useEffect(()=>{
  let live=true;setPage(undefined);setError('');
  if(open)void client.favoriteStores(session,before).then(p=>{if(live)setPage(p)}).catch(()=>{if(live)setError('تعذّر تحميل المتاجر المفضلة.')});
  return ()=>{live=false};
 },[client,session,open,before,version]);
 const theme=useDesignTheme();
 const tail=page?.items.at(-1);
 return <Card padding="md" gap="sm">
  <Button variant="secondary" expanded={open} onPress={()=>{setOpen(v=>!v);setBefore(undefined);setBack([])}}>المتاجر المفضلة</Button>
  {open?<>
   {error?<Banner tone="warning">{error}</Banner>:!page?<Stack gap="xs">
    <Body role="status" color="muted">جارٍ التحميل…</Body>
    <SkeletonCard lines={2}/>
   </Stack>:
    !page.items.length?<EmptyState icon={<Feather name="heart" size={24} color={theme.accent}/>} title="لا توجد متاجر مفضلة في هذه الصفحة."/>:
     page.items.map(s=><Button key={s.storeId} variant="ghost" onPress={()=>onOpen(s.storeId)}>{s.name}</Button>)}
   {back.length?<Button variant="ghost" onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>السابق</Button>:null}
   {page?.more&&tail?<Button variant="ghost" onPress={()=>{setBack(v=>[...v,before]);setBefore(tail.storeId)}}>المزيد</Button>:null}
   <Button variant="ghost" onPress={()=>setVersion(v=>v+1)}>تحديث القائمة</Button>
  </>:null}
 </Card>;
}
