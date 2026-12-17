import { layout, spacing } from '@bthwani/design-tokens';
import { useCallback, useEffect, useMemo, useState } from 'react';
import { Alert, Button, Card, Layout, Space, Spin, Tabs, Typography, Grid, theme } from 'antd';
import {
  ServiceError,
  type Session,
  type StoreSubmission,
  productClient,
} from '@bthwani/api-client';
import { OperatorAuth } from '../features/auth/OperatorAuth';
import { CaptainAdmissionPanel } from '../features/captains/CaptainAdmissionPanel';
import { ReturnPaymentEvidencePanel } from '../features/finance/ReturnPaymentEvidencePanel';
import { LedgerOverviewPanel } from '../features/finance/LedgerOverviewPanel';
import { WalletCreditPanel } from '../features/finance/WalletCreditPanel';
import { MerchantAdmissionPanel } from '../features/merchants/MerchantAdmissionPanel';
import { StoreReviewQueue } from '../features/stores/StoreReviewQueue';
import { ServiceAreaPanel } from '../features/geography/ServiceAreaPanel';

const Title = Typography.Title;

type AuthState = 'checking' | 'unauthenticated' | 'forbidden' | 'ready' | 'error';

const BROWSER_SESSION: Session = { mode: 'browser' };

export function App() {
  const {token}=theme.useToken();
  const screens=Grid.useBreakpoint();
  const client = useMemo(
    () => productClient(window.location.origin, window.location.origin, 'browser'),
    [],
  );
  const [authState, setAuthState] = useState<AuthState>('checking');
  const [submissions, setSubmissions] = useState<StoreSubmission[]>([]);
  const [loadingQueue, setLoadingQueue] = useState(false);
  const [bannerError, setBannerError] = useState<string | null>(null);
  const [loggingOut, setLoggingOut] = useState(false);

  const loadQueue = useCallback(async () => {
    setLoadingQueue(true);
    setBannerError(null);
    try {
      const rows = await client.storeSubmissions(BROWSER_SESSION);
      setSubmissions(rows);
      setAuthState('ready');
    } catch (err) {
      if (err instanceof ServiceError) {
        if (err.status === 401) {
          setSubmissions([]);
          setAuthState('unauthenticated');
          return;
        }
        if (err.status === 403) {
          setSubmissions([]);
          setAuthState('forbidden');
          return;
        }
      }
      setAuthState((prev) => (prev === 'ready' ? 'ready' : 'error'));
      setBannerError('تعذر تحميل قائمة المراجعة من الخادم.');
    } finally {
      setLoadingQueue(false);
    }
  }, [client]);

  useEffect(() => {
    void loadQueue();
  }, [loadQueue]);

  async function handleLogout() {
    if (loggingOut) return;
    setLoggingOut(true);
    setBannerError(null);
    try {
      await client.logout(BROWSER_SESSION);
      setSubmissions([]);
      setAuthState('unauthenticated');
    } catch {
      setBannerError('تعذر إنهاء الجلسة حاليًا.');
    } finally {
      setLoggingOut(false);
    }
  }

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
          <Card>
            <Tabs
              tabPlacement={screens.lg?'start':'top'}
              defaultActiveKey="stores"
              items={[
                {
                  key: 'stores',
                  label: 'مراجعة المتاجر',
                  children: (
                    <StoreReviewQueue
                      client={client}
                      session={BROWSER_SESSION}
                      submissions={submissions}
                      loading={loadingQueue}
                      onReload={loadQueue}
                      onUnauthorized={() => {
                        setSubmissions([]);
                        setAuthState('unauthenticated');
                      }}
                      onForbidden={() => {
                        setSubmissions([]);
                        setAuthState('forbidden');
                      }}
                    />
                  ),
                },
                {
                  key: 'wallets',
                  label: 'شحن المحافظ',
                  children: (
                    <WalletCreditPanel
                      client={client}
                      session={BROWSER_SESSION}
                      onUnauthorized={() => {
                        setSubmissions([]);
                        setAuthState('unauthenticated');
                      }}
                      onForbidden={() => {
                        setSubmissions([]);
                        setAuthState('forbidden');
                      }}
                    />
                  ),
                },
                {
                  key: 'merchants',
                  label: 'إدارة التجار',
                  children: (
                    <MerchantAdmissionPanel
                      client={client}
                      session={BROWSER_SESSION}
                      onUnauthorized={() => {
                        setSubmissions([]);
                        setAuthState('unauthenticated');
                      }}
                      onForbidden={() => {
                        setSubmissions([]);
                        setAuthState('forbidden');
                      }}
                    />
                  ),
                },
                {
                  key: 'captains',
                  label: 'إدارة الكباتن',
                  children: (
                    <CaptainAdmissionPanel
                      client={client}
                      session={BROWSER_SESSION}
                      onUnauthorized={() => {
                        setSubmissions([]);
                        setAuthState('unauthenticated');
                      }}
                      onForbidden={() => {
                        setSubmissions([]);
                        setAuthState('forbidden');
                      }}
                    />
                  ),
                },
                {
                  key: 'ledger',
                  label: 'دفتر الأستاذ',
                  children: (
                    <LedgerOverviewPanel
                      client={client}
                      session={BROWSER_SESSION}
                      onUnauthorized={() => {
                        setSubmissions([]);
                        setAuthState('unauthenticated');
                      }}
                      onForbidden={() => {
                        setSubmissions([]);
                        setAuthState('forbidden');
                      }}
                    />
                  ),
                },
                {
                  key: 'return-payment-evidence',
                  label: 'أدلة دفع المرتجعات',
                  children: (
                    <ReturnPaymentEvidencePanel
                      client={client}
                      session={BROWSER_SESSION}
                      onUnauthorized={() => {
                        setSubmissions([]);
                        setAuthState('unauthenticated');
                      }}
                      onForbidden={() => {
                        setSubmissions([]);
                        setAuthState('forbidden');
                      }}
                    />
                  ),
                },
                {
                  key: 'geography',
                  label: 'المدن ومناطق الخدمة',
                  children: (
                    <ServiceAreaPanel
                      client={client}
                      session={BROWSER_SESSION}
                      onUnauthorized={() => {
                        setSubmissions([]);
                        setAuthState('unauthenticated');
                      }}
                      onForbidden={() => {
                        setSubmissions([]);
                        setAuthState('forbidden');
                      }}
                    />
                  ),
                },
              ]}
            />
          </Card>
        </Space>
      </Layout.Content>
    </Layout>
  );
}
