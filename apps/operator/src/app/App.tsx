import { layout,spacing } from '@bthwani/design-tokens';
import { Alert,Button,Card,Grid,Layout,Space,Spin,Typography,theme,Drawer,Menu } from 'antd';
import {useState} from 'react';
import {OperatorIcon} from '../ui/OperatorIcon';
import {themes} from '@bthwani/design-tokens';
import { OperatorAuth } from '../features/auth/OperatorAuth';
import { OperatorPanels,sectionDescriptions } from '../features/dashboard/OperatorPanels';
import { useOperatorSession } from '../features/session/useOperatorSession';

const Title = Typography.Title;

type AuthState = 'checking' | 'unauthenticated' | 'forbidden' | 'ready' | 'error';

const operatorBrand=themes.light.brand;

export function App() {
  const {token}=theme.useToken();
  const screens=Grid.useBreakpoint();
  const [active,setActive]=useState('overview');
  const [drawer,setDrawer]=useState(false);
  const {client,authState,submissions,loadingQueue,bannerError,loggingOut,loadQueue,handleLogout,onUnauthorized,onForbidden}=useOperatorSession();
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
          <Space direction="vertical" size="middle" style={{ width: '100%' }}>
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
          <Space direction="vertical" size="middle" style={{ width: '100%' }}>
            <Alert type="error" showIcon title={bannerError ?? 'تعذر الاتصال بالخدمة.'} />
            <Button type="primary" onClick={() => void loadQueue()}>
              إعادة المحاولة
            </Button>
          </Space>
        </Card>
      </div>
    );
  }

  const links=[
    ['overview','مركز العمليات','overview'],['stores','مراجعة المتاجر','stores'],
    ['content-reviews','مراجعات المتاجر','catalog'],['support','دعم الطلبات','support'],
    ['merchants','إدارة التجار','merchants'],['captains','إدارة الكباتن','captains'],
    ['wallets','شحن المحافظ','wallets'],['ledger','دفتر الأستاذ','ledger'],
    ['return-payment-evidence','أدلة دفع المرتجعات','ledger'],['geography','المدن ومناطق الخدمة','geography'],
    ['security','أمان الحساب','security'],
  ] as const;
  const navigate=(key:string)=>{setActive(key);setDrawer(false);window.scrollTo({top:0});};
  const t=theme.getDesignToken();
  const navigation=<div style={{display:'flex',flexDirection:'column',height:'100%',background:t.colorPrimary}}>
   <div style={{padding:spacing.xl,color:themes.light.onBrand,background:operatorBrand}}>
    <div style={{display:"flex",alignItems:"center",gap:8,fontSize:27,fontWeight:700}}><OperatorIcon name="stores" size={29}/>بثواني</div>
    <div style={{fontSize:14}}>لوحة المشغل</div>
   </div>
   <Menu mode="inline" selectedKeys={[active]} onClick={({key})=>navigate(key)}
    style={{background:operatorBrand,color:themes.light.onBrand,border:0,flex:1,paddingInline:spacing.sm}}
    theme="dark" items={links.map(([key,label,icon])=>({key,label,icon:<OperatorIcon name={icon}/>}))}/>
  </div>;
  const heading=links.find(([key])=>key===active)?.[1]??'مركز العمليات';
  return (
    <Layout style={{minHeight:'100vh',background:token.colorBgLayout}}>
      {screens.lg?<Layout.Sider width={240} style={{position:'fixed',right:0,top:0,bottom:0,overflow:'auto',background:operatorBrand}}>{navigation}</Layout.Sider>:null}
      <Layout style={{marginRight:screens.lg?240:0,minWidth:0}}>
       <Layout.Header style={{background:token.colorBgContainer,borderBottom:`1px solid ${token.colorBorderSecondary}`,
        height:'auto',lineHeight:'normal',padding:spacing.lg,display:'flex',alignItems:'center',
        justifyContent:'space-between',gap:spacing.md,flexWrap:'wrap'}}>
        <Space>
         {!screens.lg?<Button aria-label="فتح القائمة" icon={<OperatorIcon name="menu"/>} onClick={()=>setDrawer(true)}/>:null}
         <Typography.Text strong>لوحة المشغل</Typography.Text>
        </Space>
        <Space wrap>
         {active==="overview"||active==="stores"?<Button icon={<OperatorIcon name="refresh" size={17}/>} loading={loadingQueue} onClick={()=>void loadQueue()}>تحديث القائمة</Button>:null}
         <Button icon={<OperatorIcon name="security" size={17}/>} onClick={()=>navigate('security')}>الحساب</Button>
         <Button loading={loggingOut} onClick={()=>void handleLogout()}>تسجيل الخروج</Button>
        </Space>
       </Layout.Header>
       <Layout.Content style={{padding:screens.md?spacing.xxl:spacing.lg,width:'100%',maxWidth:1600,marginInline:'auto'}}>
        <div style={{display:"flex",flexDirection:"column",gap:spacing.lg,minWidth:0}}>
         <div>
          <Typography.Title level={2} style={{margin:0}}>{heading}</Typography.Title>
          <Typography.Text type="secondary">{sectionDescriptions[active]}</Typography.Text>
         </div>
         {bannerError?<Alert type="error" showIcon title={bannerError}/>:null}
         <OperatorPanels client={client} submissions={submissions} loadingQueue={loadingQueue}
          activeKey={active} onNavigate={navigate} onReload={loadQueue} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
        </div>
       </Layout.Content>
      </Layout>
      <Drawer title="القائمة" placement="right" open={drawer} onClose={()=>setDrawer(false)} styles={{body:{padding:0}}}>{navigation}</Drawer>
    </Layout>
  );
}
