import {Tabs} from 'antd';
import {useLocation} from 'react-router';
import type {Session,productClient} from '@bthwani/api-client';
import {ApplicationAppearancePanel} from './ApplicationAppearancePanel';
import {StoreDefaultsEditor} from './StoreDefaultsEditor';
import {StoreAppearancePanel} from '../stores/StoreAppearancePanel';

export function AppearanceEditor({client,session,onUnauthorized,onForbidden}:{
 client:ReturnType<typeof productClient>;
 session:Session;
 onUnauthorized:()=>void;
 onForbidden:()=>void;
}){
 const location=useLocation();
 const initialApp=location.pathname==='/appearance/merchant'?'merchant':'customer';
 return <Tabs defaultActiveKey="applications" items={[
  {key:'applications',label:'التطبيقات',children:<ApplicationAppearancePanel key={initialApp} initialApp={initialApp} client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
  {key:'all-stores',label:'جميع المتاجر',children:<StoreDefaultsEditor client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
  {key:'store',label:'متجر محدد',children:<StoreAppearancePanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
 ]}/>;
}
