import {useEffect,useState} from 'react';
import type {Offer,productClient} from '@bthwani/api-client';
import {useDesignTheme} from '@bthwani/ui/theme';
import Feather from '@expo/vector-icons/Feather';
import {Image} from 'expo-image';
import {View} from 'react-native';

export function ProductThumbnail({uri,title}:{uri?:string;title:string}){
 const t=useDesignTheme();
 const [failed,setFailed]=useState(false);
 return uri&&!failed?<Image source={{uri}} accessibilityLabel={title} contentFit="cover" cachePolicy="none"
  onError={()=>setFailed(true)} style={{width:64,height:64,borderRadius:14}}/>:
  <View style={{width:64,height:64,alignItems:'center',justifyContent:'center',borderRadius:14,backgroundColor:t.tint}}>
   <Feather name="package" size={24} color={t.accent}/>
  </View>;
}

// The catalogue owns image eligibility. Group the visible results by Store
// and bound concurrent requests when a search spans many Stores.
export function useSearchProductImages(api:ReturnType<typeof productClient>,items:Pick<Offer,'id'|'storeId'>[]){
 const scope=items.map(item=>`${item.storeId}:${item.id}`).join(',');
 const [read,setRead]=useState<{api:typeof api;scope:string;images:Map<number,string>}>();
 useEffect(()=>{
  let live=true;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function load(){
   const groups=new Map<number,number[]>();
   for(const pair of scope.split(',')){
    const [store,item]=pair.split(':').map(Number);
    if(!store||!item)continue;
    groups.set(store,[...(groups.get(store)??[]),item]);
   }
   // The image endpoint accepts at most 24 identifiers per request.
   const queue=[...groups].flatMap(([store,ids])=>
    Array.from({length:Math.ceil(ids.length/24)},(_,index)=>[store,ids.slice(index*24,index*24+24)] as const));
   const images=new Map<number,string>();
   async function worker(){
    while(live&&queue.length){
     const group=queue.shift();
     if(!group)return;
     try{
      const rows=await api.publicCatalogImages(group[0],group[1]);
      for(const row of rows)images.set(row.itemId,row.uri);
      if(live)setRead({api,scope,images:new Map(images)});
     }catch{/* A missing image must not block product search. */}
    }
   }
   await Promise.all(Array.from({length:Math.min(4,queue.length)},()=>worker()));
   if(live){setRead({api,scope,images});timer=setTimeout(()=>void load(),60000)}
  }
  if(scope)void load();
  return ()=>{live=false;clearTimeout(timer)};
 },[api,scope]);
 return read?.api===api&&read.scope===scope?read.images:undefined;
}
