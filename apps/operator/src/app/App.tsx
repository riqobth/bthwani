import { controlMetrics,layout,spacing } from '@bthwani/design-tokens';
import { Alert,Badge,Button,Card,Grid,Layout,Space,Spin,Typography,theme,Drawer,Menu,AutoComplete,Input,Dropdown,Tooltip } from 'antd';
import {useState} from 'react';
import {useOperatorPwa} from '../features/pwa/useOperatorPwa';
import {useLocation,useNavigate} from 'react-router';
import {OperatorIcon} from '../ui/OperatorIcon';
import {matchesOperatorSearch} from '../ui/navigation-search';
import {parseIntegerInput} from '@bthwani/api-client';
import {themes} from '@bthwani/design-tokens';
import { OperatorAuth } from '../features/auth/OperatorAuth';
import { OperatorPanels,sectionDescriptions } from '../features/dashboard/OperatorPanels';
import { useOperatorSession } from '../features/session/useOperatorSession';



const operatorBrand=themes.light.brand;

const navigationGroups=[
 {key:'workspace',label:'مساحة العمل',items:[['overview','مركز العمليات','overview'],['analytics','التحليلات','analytics']]},
 {key:'commerce',label:'المتاجر والمحتوى',items:[
  ['stores','مراجعة المتاجر','stores'],['appearance','محرر المظهر','stores'],
  ['promotions','العروض والكوبونات','catalog'],['content-banners','لافتات الواجهة','stores'],['content-reviews','مراجعات المتاجر','catalog'],['merchants','إدارة التجار','merchants'],
 ]},
 {key:'operations',label:'التشغيل والدعم',items:[
  ['support','دعم الطلبات','support'],['captains','إدارة الكباتن','captains'],['fleet','الأسطول والمركبات','captains'],
  ['logistics','الطرود واللوجستيات','catalog'],['mobility','نقل الركاب','captains'],['geography','المدن ومناطق الخدمة','geography'],['policies','السياسات','security'],
 ]},
 {key:'finance',label:'المالية',items:[
  ['wallets','شحن المحافظ','wallets'],['ledger','دفتر الأستاذ','ledger'],
  ['return-payment-evidence','أدلة دفع المرتجعات','ledger'],
 ]},
 {key:'account',label:'الحساب',items:[['security','أمان الحساب','security']]},
] satisfies {key:string;label:string;items:[string,string,string][]}[];
const links=navigationGroups.flatMap(group=>group.items);
const validSections=new Set<string>(links.map(([key])=>key));

export function App() {
  const pwaInstall=useOperatorPwa();
  const {token}=theme.useToken();
  const screens=Grid.useBreakpoint();
  const location=useLocation();
  const routerNavigate=useNavigate();
  const routeParts=location.pathname.split('/').filter(Boolean);
  const firstSegment=routeParts[0];
  const active=firstSegment==='support'?'support':firstSegment==='stores'?'stores':firstSegment&&validSections.has(firstSegment)?firstSegment:'overview';
  const supportCaseId=firstSegment==='support'&&routeParts[1]?parseIntegerInput(routeParts[1],1,Number.MAX_SAFE_INTEGER):null;
  const supportTarget=supportCaseId!==null?supportCaseId:undefined;
  const storeRouteId=firstSegment==='stores'&&routeParts[1]?parseIntegerInput(routeParts[1],1,Number.MAX_SAFE_INTEGER):null;
  const storeReviewTarget=storeRouteId!==null?storeRouteId:undefined;
  const [drawer,setDrawer]=useState(false);
  const [search,setSearch]=useState("");
  const [overviewStore,setOverviewStore]=useState<{id:number}>();
  const {client,authState,submissions,openSupportCount,loadingQueue,bannerError,loggingOut,loadQueue,handleLogout,onUnauthorized,onForbidden}=useOperatorSession();
  if (authState === 'checking') {
    return (
      <div style={{ minHeight: '100vh', display: 'grid', placeItems: 'center' }}>
        <Spin size="large" />
      </div>
    );
  }

  if (authState === 'unauthenticated') {
    return <OperatorAuth client={client} onAuthenticated={loadQueue} />;
  }

  if (authState === 'forbidden') {
    return (
      <div style={{ maxWidth: layout.workspace.authWidth, margin: spacing.page+'px auto', padding: spacing.lg }}>
        <Card>
          <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
            <Alert
              type="error"
              showIcon
              title="الحساب غير مخول للوصول إلى لوحة المشغل أو موقوف."
            />
            {bannerError ? <Alert type="warning" showIcon title={bannerError} /> : null}
            <Button onClick={() => void handleLogout()} loading={loggingOut}>
              تسجيل الخروج
            </Button>
          </Space>
        </Card>
      </div>
    );
  }

  if (authState === 'error') {
    return (
      <div style={{ maxWidth: layout.workspace.authWidth, margin: spacing.page+'px auto', padding: spacing.lg }}>
        <Card>
          <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
            <Alert type="error" showIcon title={bannerError ?? 'تعذر الاتصال بالخدمة.'} />
            <Button type="primary" onClick={() => void loadQueue()}>
              إعادة المحاولة
            </Button>
          </Space>
        </Card>
      </div>
    );
  }

  const navigate=(key:string,targetId?:number)=>{
   void routerNavigate(key==='appearance-merchant'?'/appearance/merchant':(key==='support'||key==='stores')&&targetId!==undefined?`/${key}/${targetId}`:`/${key}`);
   setDrawer(false);setSearch("");setOverviewStore(undefined);window.scrollTo({top:0});
  };
  const navigation=<div style={{display:'flex',flexDirection:'column',height:'100%',background:'var(--operator-brand, '+operatorBrand+')'}}>
   <div style={{padding:spacing.xl,color:themes.light.onBrand,background:'var(--operator-brand, '+operatorBrand+')'}}>
    <div style={{display:"flex",alignItems:"center",gap:8,fontSize:27,fontWeight:700}}><OperatorIcon name="stores" size={29}/>بثواني</div>
    <div style={{fontSize:14}}>لوحة المشغل</div>
   </div>
   <Menu mode="inline" selectedKeys={[active]} onClick={({key})=>navigate(key)}
    style={{background:'var(--operator-brand, '+operatorBrand+')',color:themes.light.onBrand,border:0,flex:1,paddingInline:spacing.sm}}
    theme="dark" items={navigationGroups.map(group=>({
     type:'group' as const,key:group.key,label:group.label,
     children:group.items.map(([key,label,icon])=>({
      key,
      label:key==='stores'&&submissions.length>0?<span style={{display:'inline-flex',alignItems:'center',gap:8}}>{label}<span aria-hidden="true"><Badge count={submissions.length} size="small"/></span></span>:key==='support'&&openSupportCount>0?<span style={{display:'inline-flex',alignItems:'center',gap:8}}>{label}<span aria-hidden="true"><Badge count={openSupportCount} overflowCount={99} size="small"/></span></span>:label,
      icon:<OperatorIcon name={icon}/>,
     })),
    }))}/>
  </div>;
  const searchId=parseIntegerInput(search,1,Number.MAX_SAFE_INTEGER);
  const heading=links.find(([key])=>key===active)?.[1]??'مركز العمليات';
  return (
    <Layout style={{minHeight:'100vh',background:token.colorBgLayout}}>
      {screens.lg?<Layout.Sider width={240} style={{position:'fixed',right:0,top:0,bottom:0,overflow:'auto',background:'var(--operator-brand, '+operatorBrand+')'}}>{navigation}</Layout.Sider>:null}
      <Layout style={{marginRight:screens.lg?240:0,minWidth:0}}>
       <Layout.Header style={{background:token.colorBgContainer,borderBottom:`1px solid ${token.colorBorderSecondary}`,
        height:'auto',lineHeight:'normal',padding:spacing.lg,display:'flex',alignItems:'center',
        justifyContent:'space-between',gap:spacing.md,flexWrap:'wrap'}}>
        <div className="operator-header-start">
         {!screens.lg?<Button style={{minWidth:controlMetrics.compactHeight,minHeight:controlMetrics.compactHeight}} aria-label="فتح القائمة" icon={<OperatorIcon name="menu"/>} onClick={()=>setDrawer(true)}/>:null}
         <AutoComplete className="operator-global-search" value={search} onChange={setSearch}
          options={[
           ...(searchId!==null?[{value:"case:"+searchId,label:"فتح حالة الدعم #"+searchId}]:[]),
           ...links.filter(([,label])=>matchesOperatorSearch(search,[label])).map(([key,label])=>({value:'section:'+key,label})),
           ...submissions.filter(s=>matchesOperatorSearch(search,[s.name,s.city,s.id])).slice(0,8)
            .map(s=>({value:'store:'+s.id,label:s.name+' · '+s.city+' · #'+s.id})),
          ]}
          onSelect={value=>{
           if(value.startsWith('case:'))navigate('support',Number(value.slice(5)));
           else if(value.startsWith('section:'))navigate(value.slice(8));
           else {const store=submissions.find(s=>'store:'+s.id===value);if(store){navigate('overview');setOverviewStore({id:store.id});}}
          }}>
          <Input prefix={<OperatorIcon name="search" size={18}/>} placeholder="ابحث في الأقسام والمتاجر أو برقم حالة الدعم" aria-label="البحث في الأقسام والمتاجر وحالات الدعم"/>
         </AutoComplete>
        </div>
        <Space wrap>
         {pwaInstall}
         <Tooltip title="حالات الدعم المفتوحة"><Badge count={openSupportCount} overflowCount={99} size="small"><Button style={{minWidth:controlMetrics.compactHeight,minHeight:controlMetrics.compactHeight}} aria-label="حالات الدعم" icon={<OperatorIcon name="bell"/>} onClick={()=>navigate('support')}/></Badge></Tooltip>
         <Dropdown trigger={['click']} menu={{items:[{key:'security',label:'أمان الحساب'},{key:'logout',label:'تسجيل الخروج',danger:true}],
          onClick:({key})=>key==='security'?navigate('security'):void handleLogout()}}>
          <Button loading={loggingOut} icon={<OperatorIcon name="security" size={17}/>}>الحساب</Button>
         </Dropdown>
        </Space>
       </Layout.Header>
       <Layout.Content style={{padding:screens.md?spacing.xxl:spacing.lg,width:'100%',maxWidth:1600,marginInline:'auto'}}>
        <div style={{display:"flex",flexDirection:"column",gap:spacing.lg,minWidth:0}}>
         <div className={active==="overview"?"operator-page-heading":undefined}>
          <Typography.Title level={2} style={{margin:0}}>{heading}</Typography.Title>
          <Typography.Text type="secondary">{sectionDescriptions[active]}</Typography.Text>
         </div>
         {bannerError?<Alert type="error" showIcon title={bannerError}/>:null}
         <OperatorPanels client={client} submissions={submissions} loadingQueue={loadingQueue}
          activeKey={active} storeTarget={overviewStore} storeReviewTarget={storeReviewTarget} supportTarget={supportTarget} onNavigate={navigate} onReload={loadQueue} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
        </div>
       </Layout.Content>
      </Layout>
      <Drawer title="القائمة" placement="right" open={drawer} onClose={()=>setDrawer(false)} styles={{body:{padding:0}}}>{navigation}</Drawer>
    </Layout>
  );
}
