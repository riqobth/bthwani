import {Tabs} from 'antd';
import type {Session,productClient} from '@bthwani/api-client';
import {ApplicationAppearancePanel} from './ApplicationAppearancePanel';
import {StoreDefaultsEditor} from './StoreDefaultsEditor';
import {StoreAppearancePanel} from '../stores/StoreAppearancePanel';

export function AppearanceEditor({client,session}:{client:ReturnType<typeof productClient>;session:Session}){
 return <Tabs defaultActiveKey="applications" items={[
  {key:'applications',label:'التطبيقات',children:<ApplicationAppearancePanel client={client} session={session}/>},
  {key:'all-stores',label:'جميع المتاجر',children:<StoreDefaultsEditor client={client} session={session}/>},
  {key:'store',label:'متجر محدد',children:<StoreAppearancePanel client={client} session={session}/>},
 ]}/>;
}
