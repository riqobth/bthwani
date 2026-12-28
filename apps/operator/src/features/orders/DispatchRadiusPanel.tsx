import { useCallback, useEffect, useState } from 'react';
import { Alert, Button, Card, InputNumber, Space, Tag, Typography } from 'antd';
import {
  type DispatchRadiusState,
  ServiceError,
  type Session,
  type productClient,
} from '@bthwani/api-client';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';

type OperatorClient = ReturnType<typeof productClient>;

interface DispatchRadiusPanelProps {
  client: OperatorClient;
  session: Session;
  orderId: number;
  onUnauthorized: () => void;
  onForbidden: () => void;
}

export function DispatchRadiusPanel({
  client,
  session,
  orderId,
  onUnauthorized,
  onForbidden,
}: DispatchRadiusPanelProps) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [state, setState] = useState<DispatchRadiusState | null>(null);
  const [lat, setLat] = useState<number | null>(null);
  const [lng, setLng] = useState<number | null>(null);
  const [loading, setLoading] = useState(false);
  const [expanding, setExpanding] = useState(false);
  const [notice, setNotice] = useState<{ type: 'success' | 'warning' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const s = await client.getOrderDispatchRadius(session, orderId);
      setState(s);
    } catch (err) {
      if (err instanceof ServiceError && err.status === 404) {
        setState(null);
      } else if (err instanceof ServiceError && (err.status === 401 || err.status === 403)) {
        handleScopedError(err);
      }
    } finally {
      setLoading(false);
    }
  }, [client, session, orderId, handleScopedError]);

  useEffect(() => {
    void load();
  }, [load]);

  const handleExpand = async () => {
    if (lat === null || lng === null || !Number.isFinite(lat) || !Number.isFinite(lng) ||
      lat < -90 || lat > 90 || lng < -180 || lng > 180) {
      setNotice({ type: 'warning', text: 'أدخل إحداثيات نقطة انطلاق الطلب الصحيحة أولًا.' });
      return;
    }
    setExpanding(true);
    setNotice(null);
    try {
      const next = await client.expandOrderDispatchRadius(session, orderId, {
        originLatitude: lat,
        originLongitude: lng,
        baseRadiusMeters: 2000,
        stepMeters: 1500,
        maxRadiusMeters: 10000,
      });
      setState(next);
      setNotice({
        type: 'success',
        text: `نطاق البحث الحالي: ${(next.currentRadiusMeters / 1000).toFixed(1)} كم — كباتن مؤهلون: ${next.matchedCaptainCount}.`,
      });
    } catch (err) {
      if (err instanceof ServiceError) {
        if (err.status === 401 || err.status === 403) {
          handleScopedError(err);
          return;
        }
        if (err.status === 409) {
          setNotice({ type: 'warning', text: 'الطلب لم يعد معروضًا أو تم بلوغ أقصى نطاق بحث مسموح.' });
          return;
        }
      }
      setNotice({ type: 'error', text: 'تعذر توسيع نطاق البحث.' });
    } finally {
      setExpanding(false);
    }
  };

  return (
    <Card size="small" title="توسيع نطاق البحث التدريجي عن كابتن">
      <Space orientation="vertical" size={8} style={{ width: '100%' }}>
        {notice ? <Alert type={notice.type} showIcon title={notice.text} closable onClose={() => setNotice(null)} /> : null}
        {state ? (
          <Space wrap>
            <Tag color="processing">الخطوة {state.expansionStep}</Tag>
            <Tag color={state.atMaxRadius ? 'warning' : 'success'}>
              النطاق: {(state.currentRadiusMeters / 1000).toFixed(1)} / {(state.maxRadiusMeters / 1000).toFixed(1)} كم
            </Tag>
            <Typography.Text>كباتن مؤهلون ضمن النطاق: {state.matchedCaptainCount}</Typography.Text>
          </Space>
        ) : (
          <Typography.Text type="secondary">لم يبدأ توسيع نطاق البحث لهذا الطلب بعد.</Typography.Text>
        )}
        <Space wrap>
          <InputNumber aria-label="خط عرض نقطة الانطلاق" placeholder="خط العرض" min={-90} max={90} value={lat} onChange={setLat} step={0.001} style={{ width: 120 }} />
          <InputNumber aria-label="خط طول نقطة الانطلاق" placeholder="خط الطول" min={-180} max={180} value={lng} onChange={setLng} step={0.001} style={{ width: 120 }} />
          <Button size="small" onClick={() => void load()} loading={loading}>تحديث</Button>
          <Button size="small" type="primary" disabled={Boolean(state?.atMaxRadius) || lat === null || lng === null} loading={expanding} onClick={() => void handleExpand()}>
            {state ? 'توسيع النطاق (+1.5 كم)' : 'بدء البحث (2 كم)'}
          </Button>
        </Space>
        {state && state.candidates.length > 0 ? (
          <Space wrap>
            {state.candidates.slice(0, 6).map((c) => (
              <Tag key={c.captainId}>كابتن #{c.captainId} · {(c.distanceMeters / 1000).toFixed(1)} كم</Tag>
            ))}
          </Space>
        ) : null}
      </Space>
    </Card>
  );
}
