import { useEffect, useMemo, useState } from 'react';
import { Alert, Button, Card, Col, Row, Select, Space, Tag, Typography } from 'antd';
import {
  ServiceError,
  type ApplicationAppearanceState,
  type Session,
  type StoreCommission,
  type productClient,
} from '@bthwani/api-client';
import { OperatorIcon } from '../../ui/OperatorIcon';
import { ServicePolicyPanel } from '../services/ServicePolicyPanel';
import { ParcelPolicyPanel } from '../logistics/ParcelPolicyPanel';

type OperatorClient = ReturnType<typeof productClient>;
type Props = {
  client: OperatorClient;
  session: Session;
  active: boolean;
  onNavigate: (key: string, targetId?: number, storeId?: number) => void;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

type Readback<T> =
  | { state: 'loading' }
  | { state: 'error' }
  | { state: 'ready'; value: T };

// Each owner loads independently. A failed refresh must never display stale
// values as current, and a late response must not survive navigation or a newer read.
function usePolicyReadback<T>(
  read: (() => Promise<T>) | null,
  refresh: number,
  onUnauthorized: () => void,
  onForbidden: () => void,
) {
  const [entry, setEntry] = useState<{ read: () => Promise<T>; refresh: number; result: Readback<T> }>();
  useEffect(() => {
    if (!read) return;
    let current = true;
    let generation = 0;
    const load = () => {
      const attempt = ++generation;
      setEntry({ read, refresh, result: { state: 'loading' } });
      void read().then(
        value => { if (current && attempt === generation) setEntry({ read, refresh, result: { state: 'ready', value } }); },
        error => {
          if (!current || attempt !== generation) return;
          setEntry({ read, refresh, result: { state: 'error' } });
          if (error instanceof ServiceError && error.status === 401) onUnauthorized();
          else if (error instanceof ServiceError && error.status === 403) onForbidden();
        },
      );
    };
    const onVisible = () => { if (document.visibilityState === 'visible') load(); };
    load();
    window.addEventListener('focus', load);
    document.addEventListener('visibilitychange', onVisible);
    return () => {
      current = false;
      window.removeEventListener('focus', load);
      document.removeEventListener('visibilitychange', onVisible);
    };
  }, [read, refresh, onUnauthorized, onForbidden]);
  return read && entry?.read === read && entry.refresh === refresh ? entry.result : { state: 'loading' as const };
}

function ReadbackError() {
  return <Alert type="warning" showIcon title="تعذر تحميل القيمة الحالية. حدّث القائمة للمحاولة مجددًا." />;
}

function CommissionPolicy({ active, client, session, onNavigate, onUnauthorized, onForbidden, refresh }: Props & { refresh: number }) {
  const read = useMemo(() => active ? () => client.operatorStoreCommissions(session) : null, [active, client, session]);
  const result = usePolicyReadback<StoreCommission[]>(read, refresh, onUnauthorized, onForbidden);
  const [storeId, setStoreId] = useState<number>();
  const selected = result.state === 'ready' ? result.value.find(item => item.storeId === storeId) : undefined;
  return (
    <Card title="العمولات والاتفاقيات" extra={<Tag>المالية</Tag>}>
      <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
        <Typography.Text>تحدد الاتفاقيات شروط العمولة لكل متجر. إدارة الشروط والمراجعة في المالية.</Typography.Text>
        {result.state === 'loading' ? <Typography.Text type="secondary">جارٍ تحميل العمولات…</Typography.Text> :
          result.state === 'error' ? <ReadbackError /> :
          <>
            <Tag color="processing">إعدادات المالية التجريبية</Tag>
            <Typography.Text type="secondary">
              {result.value.length} متجر لديه إعداد عمولة ظاهر. تُراجع تغييرات الشروط في المالية.
            </Typography.Text>
            {result.value.length > 0 ? <>
              <Select aria-label="متجر العمولة" showSearch optionFilterProp="label" allowClear
                placeholder="اختر متجرًا لعرض العمولة" value={selected?.storeId}
                onChange={setStoreId}
                options={result.value.map(item => ({ value: item.storeId, label: `${item.storeName} · #${item.storeId}` }))} />
              {selected ? <Typography.Text strong>{`العمولة الحالية · ${(selected.commissionBps / 100).toFixed(2)}%`}</Typography.Text> : null}
            </> : null}
          </>}
        <Button onClick={() => onNavigate('ledger', undefined, selected?.storeId)}>
          {selected ? 'إدارة عمولة المتجر المحدد' : 'فتح إدارة العمولات'}
        </Button>
      </Space>
    </Card>
  );
}

function AppearancePolicy({ active, client, session, onNavigate, onUnauthorized, onForbidden, refresh }: Props & { refresh: number }) {
  const read = useMemo(() => active ? () => client.operatorApplicationAppearance(session, 'merchant') : null, [active, client, session]);
  const result = usePolicyReadback<ApplicationAppearanceState>(read, refresh, onUnauthorized, onForbidden);
  return (
    <Card title="تخصيص تطبيق التاجر" extra={<Tag>المظهر</Tag>}>
      <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
        <Typography.Text>تحدد المنصة ما إذا كان التاجر يستطيع تخصيص مظهر تطبيقه الشخصي.</Typography.Text>
        {result.state === 'loading' ? <Typography.Text type="secondary">جارٍ تحميل السياسة…</Typography.Text> :
          result.state === 'error' ? <ReadbackError /> :
          <Space wrap>
            <Tag color={result.value.published.personalAllowed ? 'success' : 'default'}>
              {result.value.published.personalAllowed ? 'التخصيص مسموح' : 'التخصيص موقوف'}
            </Tag>
            <Typography.Text type="secondary">
              {result.value.publishedRevision ? `الإصدار المنشور #${result.value.publishedRevision}` : 'الإعداد الافتراضي'}
            </Typography.Text>
          </Space>}
        <Button onClick={() => onNavigate('appearance-merchant')}>إدارة تخصيص التاجر</Button>
      </Space>
    </Card>
  );
}

export function PoliciesPanel(props: Props) {
  const [refresh, setRefresh] = useState(0);
  return (
    <Space orientation="vertical" size="large" style={{ width: '100%' }}>
      <div className="operator-overview-toolbar" style={{ marginBottom: 0 }}>
        <Typography.Text type="secondary">السياسات العامة للمنصة. تُدار الأعمال اليومية من أقسامها المختصة.</Typography.Text>
        <Button icon={<OperatorIcon name="refresh" size={17} />} onClick={() => setRefresh(n => n + 1)}>
          تحديث السياسات
        </Button>
      </div>
      <Typography.Title level={4} style={{ margin: 0 }}>السياسات المتاحة</Typography.Title>
      <Row gutter={[16, 16]}>
        <Col xs={24} xl={12}><AppearancePolicy {...props} refresh={refresh} /></Col>
        <Col xs={24} xl={12}><CommissionPolicy {...props} refresh={refresh} /></Col>
      </Row>
      <ServicePolicyPanel client={props.client} session={props.session} active={props.active} refresh={refresh}
        onUnauthorized={props.onUnauthorized} onForbidden={props.onForbidden} />
      {props.active ? <ParcelPolicyPanel client={props.client} session={props.session}
        onUnauthorized={props.onUnauthorized} onForbidden={props.onForbidden} /> : null}
      <Card title="قرارات لم تُعتمد بعد">
        <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
          <div>
            <Typography.Text strong>شروط الإلغاء والاسترداد</Typography.Text> <Tag>بانتظار الاعتماد</Tag>
            <div><Typography.Text type="secondary">تستمر معالجة الطلبات وفق حالتها في قسم الدعم والتجارة.</Typography.Text></div>
            <Button size="small" onClick={() => props.onNavigate('support')}>دعم الطلبات</Button>
          </div>
          <div>
            <Typography.Text strong>الخصوصية وحقوق الحساب</Typography.Text> <Tag>بانتظار الاعتماد</Tag>
            <div><Typography.Text type="secondary">تحتاج قواعد الاحتفاظ والحذف إلى قرار صاحب الصلاحية.</Typography.Text></div>
          </div>
        </Space>
      </Card>
    </Space>
  );
}
