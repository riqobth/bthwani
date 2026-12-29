import {useEffect} from 'react';
import type {BasketReminderItem,ProductClient,Session} from '@bthwani/api-client';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import {BasketReminderMonitor} from './BasketReminderMonitor';

export function VerifiedBasketReminder({client,session,scope,owner,canEdit,book,onOpen}:{
 client:ProductClient;session?:Session;scope?:string;owner?:string;canEdit:boolean;book:CartDraftBook;onOpen:(items:BasketReminderItem[],id:number)=>void;
}){
 const {sync}=book;
 useEffect(()=>{sync(owner,canEdit)},[owner,canEdit,sync]);
 return session&&scope&&canEdit?<BasketReminderMonitor key={scope} client={client} session={session} scope={scope} book={book} onOpen={onOpen}/>:null;
}
