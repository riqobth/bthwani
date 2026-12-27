import {useCallback,useEffect,useState} from 'react';
import type {Session} from '@bthwani/api-client';
import type { ProductClient as Client } from '@bthwani/api-client';
import {readFavoriteStoreIds} from './favorite-store-ids';

type Read={client:Client;session:Session;scope:string;revision:number;ids:Set<number>|null};

export function useMarketplaceFavoriteIds(client:Client,session:Session|undefined,scope:string|undefined,enabled:boolean){
 const [read,setRead]=useState<Read>();
 const [revision,setRevision]=useState(0);
 const refresh=useCallback(()=>setRevision(value=>value+1),[]);
 useEffect(()=>{
  if(!enabled||!session||!scope){setRead(undefined);return}
  let current=true;
  void readFavoriteStoreIds(before=>client.favoriteStores(session,before),()=>current).then(
   ids=>{if(current&&ids)setRead({client,session,scope,revision,ids})},
   ()=>{if(current)setRead({client,session,scope,revision,ids:null})},
  );
  return ()=>{current=false};
 },[client,session,scope,enabled,revision]);
 const current=enabled&&read?.client===client&&read.session===session&&read.scope===scope&&read.revision===revision?read:undefined;
 return {ids:current?.ids,status:!enabled?'idle' as const:!current?'loading' as const:
  current.ids?'ready' as const:'error' as const,refresh};
}
