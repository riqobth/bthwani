import {useEffect} from 'react';
import type {ProductClient,Session} from '@bthwani/api-client';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import {BasketReminderMonitor} from './BasketReminderMonitor';

export function VerifiedBasketReminder({client,session,scope,owner,canEdit,book}:{
 client:ProductClient;session?:Session;scope?:string;owner?:string;canEdit:boolean;book:CartDraftBook;
}){
 const {sync}=book;
 useEffect(()=>{sync(owner,canEdit)},[owner,canEdit,sync]);
 return session&&scope&&canEdit?<BasketReminderMonitor key={scope} client={client} session={session} scope={scope} book={book}/>:null;
}
