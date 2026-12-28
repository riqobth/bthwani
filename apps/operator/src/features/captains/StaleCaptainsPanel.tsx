import { useCallback, useEffect, useState } from 'react';
import { Alert, Button, Card, InputNumber, Space, Table, Tag, Typography } from 'antd';
import type { ColumnsType } from 'antd/es/table';
import {
  type CaptainFreshnessStatus,
  ServiceError,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import { formatProductDateTime } from '@bthwani/ui/shared/product-date-time';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type OperatorClient = ReturnType<typeof productClient>;

interface StaleCaptainsPanelProps {
  client: OperatorClient;
  session: Session;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

export function StaleCaptainsPanel({
  client,
  session,
  onUnauthorized,
  onForbidden,
}: StaleCaptainsPanelProps) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [threshold, setThreshold] = useState(15);
  const [rows, setRows] = useState<CaptainFreshnessStatus[]>([]);
  const [loading, setLoading] = useState(false);
  const [evaluating, setEvaluating] = useState(false);
  const [notice, setNotice] = useState<{ type: 'success' | 'error' | 'warning'; text: string } | null>(null);

  const handleError = useCallback(
    (err: unknown, fallback: string) => {
      if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        handleScopedError(err);
        return;
      }
      setNotice({ type: 'error', text: fallback });
    },
    [handleScopedError],
  );

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const list = await client.listStaleCaptains(session, threshold);
      setRows(list);
    } catch (err) {
      handleError(err, 'تعذر تحميل حالة حداثة مواقع الكباتن.');
    } finally {
      setLoading(false);
    }
  }, [client, session, threshold, handleError]);

  useEffect(() => {
    void load();
  }, [load]);

  const handleEvaluate = async () => {
    setEvaluating(true);
    setNotice(null);
    try {
      const result = await client.evaluateStaleCaptains(session, threshold);
      setNotice({
        type: result.newlyExcludedCount > 0 ? 'warning' : 'success',
        text: `تم فحص الكباتن المتاحين: استُبعد ${result.newlyExcludedCount} جديدًا (إجمالي المستبعدين: ${result.totalExcludedCount}).`,
      });
      await load();
    } catch (err) {
      handleError(err, 'تعذر تنفيذ فحص المواقع المتقادمة.');
    } finally {
      setEvaluating(false);
    }
  };

  const columns: ColumnsType<CaptainFreshnessStatus> = [
    {
      title: 'الكابتن',
      dataIndex: 'captainId',
      key: 'captainId',
      render: (id: number) => `#${id}`,
    },
    {
      title: 'آخر تحديث للموقع',
      key: 'lastHeartbeat',
      render: (_, r) =>
        r.lastHeartbeatAt
          ? `${formatProductDateTime(r.lastHeartbeatAt)} (${r.ageMinutes ?? 0} د)`
          : 'لم يُرسل موقع بعد',
    },
    {
      title: 'الحالة',
      key: 'status',
      render: (_, r) => {
        if (r.staleLocationExcluded) return <Tag color="error">مستبعد مؤقتًا (موقع متقادم)</Tag>;
        if (r.isStale) return <Tag color="warning">متقادم بانتظار الفحص</Tag>;
        return <Tag color="success">نشط ومحدّث</Tag>;
      },
    },
    {
      title: 'وقت التنبيه',
      key: 'alertedAt',
      render: (_, r) =>
        r.staleLocationAlertedAt ? formatProductDateTime(r.staleLocationAlertedAt) : '—',
    },
  ];

  return (
    <Card
      title="حداثة مواقع الكباتن واستبعاد غير النشطين"
      extra={
        <Space>
          <InputNumber
            aria-label="حد التقادم بالدقائق"
            min={1}
            max={120}
            value={threshold}
            onChange={(v) => { if (typeof v === 'number' && v >= 1 && v <= 120) setThreshold(v); }}
            addonAfter="دقيقة"
            style={{ width: 130 }}
          />
          <Button onClick={() => void load()} loading={loading}>تحديث</Button>
          <Button type="primary" onClick={() => void handleEvaluate()} loading={evaluating}>
            فحص واستبعاد المتقادمين
          </Button>
        </Space>
      }
    >
      <Space orientation="vertical" size={12} style={{ width: '100%' }}>
        <Alert
          type="info"
          showIcon
          title="الاستبعاد المؤقت لا يُظهر الإحداثيات الدقيقة"
          description="تُستبعد الكباتن ذوو الموقع المتقادم مؤقتًا من الإسناد التلقائي مع إرسال تنبيه لهم، ويعودون تلقائيًا فور إرسال نبضة موقع جديدة."
        />
        {notice ? <Alert type={notice.type} showIcon title={notice.text} closable onClose={() => setNotice(null)} /> : null}
        <Table<CaptainFreshnessStatus>
          rowKey="captainId"
          columns={columns}
          dataSource={rows}
          loading={loading}
          pagination={{ pageSize: 10, hideOnSinglePage: true, showSizeChanger: false }}
          scroll={{ x: 'max-content' }}
          locale={{ emptyText: <Typography.Text type="secondary">لا يوجد كباتن متاحون حاليًا.</Typography.Text> }}
        />
      </Space>
    </Card>
  );
}
