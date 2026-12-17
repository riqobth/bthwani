import {
type Session
} from '@bthwani/api-client';
import { layout,spacing } from '@bthwani/design-tokens';
import { Alert,Button,Card,Grid,Layout,Space,Spin,Typography,theme } from 'antd';
import { OperatorAuth } from '../features/auth/OperatorAuth';
import { OperatorPanels } from '../features/dashboard/OperatorPanels';
import { useOperatorSession } from '../features/session/useOperatorSession';

const Title = Typography.Title;

type AuthState = 'checking' | 'unauthenticated' | 'forbidden' | 'ready' | 'error';

const BROWSER_SESSION: Session = { mode: 'browser' };

export function App() {
  const {token}=theme.useToken();
  const screens=Grid.useBreakpoint();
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

  return (
    <Layout style={{ minHeight: '100vh', background: token.colorBgLayout }}>
      <Layout.Header
        style={{
          background: token.colorBgContainer,
          borderBottom: `1px solid ${token.colorBorderSecondary}`,
          paddingInline: spacing.xxl,
          height: 'auto',
          lineHeight: 'normal',
          paddingBlock: spacing.lg,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          flexWrap: 'wrap',
          gap: spacing.md,
        }}
      >
        <Title level={4} style={{ margin: 0, color: token.colorPrimary }}>
          لوحة المشغل — بثواني
        </Title>
        <Space wrap>
          <Button onClick={() => void loadQueue()} loading={loadingQueue}>
            تحديث القائمة
          </Button>
          <Button onClick={() => void handleLogout()} loading={loggingOut}>
            تسجيل الخروج
          </Button>
        </Space>
      </Layout.Header>
      <Layout.Content style={{ padding: screens.md?spacing.xxl:spacing.lg, maxWidth: layout.workspace.maxContent, width: '100%', marginInline: 'auto' }}>
        <Space direction="vertical" size="middle" style={{ width: '100%' }}>
          {bannerError ? <Alert type="error" showIcon title={bannerError} /> : null}
          <OperatorPanels client={client} submissions={submissions} loadingQueue={loadingQueue}
           wide={!!screens.lg} onReload={loadQueue} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>

        </Space>
      </Layout.Content>
    </Layout>
  );
}
