import { useEffect, useState } from 'react';
import { Alert, Button, Card, Space, Table, Tag, Typography } from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  ServiceError,
  type ApplicationAppearanceState,
  type Session,
  type StoreCommission,
  type productClient,
} from '@bthwani/api-client';
import { OperatorIcon } from '../../ui/OperatorIcon';

type OperatorClient = ReturnType<typeof productClient>;

interface PoliciesPanelProps {
  client: OperatorClient;
  session: Session;
  onNavigate: (key: string) => void;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

const commissionColumns: ColumnsType<StoreCommission> = [
  { title: 'رقم المتجر', dataIndex: 'storeId', key: 'storeId', width: 110 },
  { title: 'اسم المتجر', dataIndex: 'storeName', key: 'storeName' },
  { title: 'العمولة (bps)', dataIndex: 'commissionBps', key: 'commissionBps', width: 140 },
];

export function PoliciesPanel({
  client,
  session,
  onNavigate,
  onUnauthorized,
  onForbidden,
}: PoliciesPanelProps) {
  const [commissions, setCommissions] = useState<StoreCommission[] | null>(null);
  const [merchantAppearance, setMerchantAppearance] = useState<ApplicationAppearanceState | null>(null);
  const [loading, setLoading] = useState(true);
  const [failed, setFailed] = useState(false);
  const [refresh, setRefresh] = useState(0);

  // biome-ignore lint/correctness/useExhaustiveDependencies: refresh triggers an explicit reload from the domain owners.
  useEffect(() => {
    let active = true;
    setLoading(true);
    setFailed(false);
    void Promise.allSettled([
      client.operatorStoreCommissions(session),
      client.operatorApplicationAppearance(session, 'merchant'),
    ]).then(([commResult, appResult]) => {
      if (!active) return;
      for (const result of [commResult, appResult]) {
        if (result.status === 'rejected' && result.reason instanceof ServiceError) {
          if (result.reason.status === 401) {
            onUnauthorized();
            return;
          }
          if (result.reason.status === 403) {
            onForbidden();
            return;
          }
        }
      }
      setCommissions(commResult.status === 'fulfilled' ? commResult.value : null);
      setMerchantAppearance(appResult.status === 'fulfilled' ? appResult.value : null);
      setFailed(commResult.status === 'rejected' || appResult.status === 'rejected');
      setLoading(false);
    });
    return () => {
      active = false;
    };
  }, [client, session, refresh, onUnauthorized, onForbidden]);

  return (
    <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
      <div className="operator-overview-toolbar" style={{ marginBottom: 0 }}>
        <Typography.Text type="secondary">
          تبقى صلاحيات التعديل والكتابة عند المالك المعماري لكل سياسة.
        </Typography.Text>
        <Button
          icon={<OperatorIcon name="refresh" size={17} />}
          loading={loading}
          onClick={() => setRefresh((n) => n + 1)}
        >
          تحديث السياسات
        </Button>
      </div>

      {failed ? (
        <Alert
          type="warning"
          showIcon
          title="تعذّر تحميل بعض السياسات الحالية."
          action={<Button onClick={() => setRefresh((n) => n + 1)}>إعادة المحاولة</Button>}
        />
      ) : null}

      <Card
        title="سياسة العمولات والاتفاقيات التجارية"
        extra={<Tag color="processing">المصدر: المالية</Tag>}
      >
        <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
          <Typography.Text type="secondary">
            إعدادات للبيئة التجريبية فقط؛ ليست اتفاقيات تجارية معتمدة. تحافظ الطلبات السابقة على شروطها التاريخية.
          </Typography.Text>
          {commissions !== null ? (
            <Table<StoreCommission>
              rowKey="storeId"
              columns={commissionColumns}
              dataSource={commissions}
              loading={loading}
              pagination={{ pageSize: 6, hideOnSinglePage: true }}
              scroll={{ x: 'max-content' }}
              locale={{
                emptyText: (
                  <Typography.Text type="secondary">لا توجد متاجر مسجلة حاليًا.</Typography.Text>
                ),
              }}
            />
          ) : loading ? (
            <Typography.Text type="secondary">جارٍ قراءة العمولات…</Typography.Text>
          ) : null}
          <Button type="primary" onClick={() => onNavigate('ledger')}>
            إدارة العمولات في دفتر الأستاذ
          </Button>
        </Space>
      </Card>

      <Card
        title="سياسة تخصيص مظهر تطبيق التاجر"
        extra={<Tag color="processing">المصدر: المظهر</Tag>}
      >
        <Space orientation="vertical" size="small" style={{ width: '100%' }}>
          {merchantAppearance ? (
            <>
              <Space wrap>
                <Tag color={merchantAppearance.published.personalAllowed ? 'success' : 'default'}>
                  {merchantAppearance.published.personalAllowed
                    ? 'التخصيص الشخصي مسموح للتاجر'
                    : 'التخصيص الشخصي موقوف'}
                </Tag>
                <Typography.Text type="secondary">
                  {merchantAppearance.publishedRevision
                    ? `الإصدار المنشور #${merchantAppearance.publishedRevision}`
                    : 'لا توجد نسخة منشورة بعد (الإعداد الافتراضي)'}
                </Typography.Text>
              </Space>
              <Typography.Text type="secondary">
                يطبق الخادم هذه السياسة عند كل حفظ لتخصيص التاجر، ولا يؤثر التخصيص الشخصي على أي متجر.
              </Typography.Text>
            </>
          ) : loading ? (
            <Typography.Text type="secondary">جارٍ قراءة سياسة المظهر…</Typography.Text>
          ) : null}
          <Button onClick={() => onNavigate('appearance')}>تعديل سياسة المظهر</Button>
        </Space>
      </Card>

      <Card title="سياسات قيد الاستكمال (بانتظار اعتماد المالك)">
        <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
          <Space orientation="vertical" size="small" style={{ width: '100%' }}>
            <Space wrap>
              <Typography.Text strong>قواعد الإلغاء والاسترداد</Typography.Text>
              <Tag>غير مفعّل بعد</Tag>
            </Space>
            <Typography.Text type="secondary">
              المالك: التجارة (#52). لا تُطبّق شروط تجارية أو قانونية افتراضية قبل اعتماد المالك.
            </Typography.Text>
            <Space wrap>
              <Button size="small" onClick={() => onNavigate('support')}>
                دعم الطلبات
              </Button>
              <Button size="small" onClick={() => onNavigate('return-payment-evidence')}>
                أدلة دفع المرتجعات
              </Button>
            </Space>
          </Space>

          <Space orientation="vertical" size="small" style={{ width: '100%' }}>
            <Space wrap>
              <Typography.Text strong>الخصوصية والاحتفاظ بالبيانات وحقوق الحساب</Typography.Text>
              <Tag>غير مفعّل بعد</Tag>
            </Space>
            <Typography.Text type="secondary">
              المالك: الهوية (#53). تُحفظ السجلات المالية غير القابلة للتعديل عند أي سياسة حذف مستقبلية.
            </Typography.Text>
            <Button size="small" onClick={() => onNavigate('security')}>
              أمان الحساب
            </Button>
          </Space>
        </Space>
      </Card>
    </Space>
  );
}
