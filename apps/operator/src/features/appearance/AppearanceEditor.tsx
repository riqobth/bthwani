import {useLocation} from 'react-router';
import type {Session,productClient} from '@bthwani/api-client';
import {ApplicationAppearancePanel} from './ApplicationAppearancePanel';

export function AppearanceEditor({client,session,onUnauthorized,onForbidden}:{
 client:ReturnType<typeof productClient>;
 session:Session;
 onUnauthorized:()=>void;
 onForbidden:()=>void;
}){
 const location=useLocation();
 const initialApp=location.pathname==='/appearance/merchant'?'merchant':'customer';
 return <section aria-label="التطبيقات">
  <ApplicationAppearancePanel key={initialApp} initialApp={initialApp} client={client} session={session}
   onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
 </section>;
}
