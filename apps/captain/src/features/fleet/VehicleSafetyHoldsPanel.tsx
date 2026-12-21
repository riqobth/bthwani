import { useCallback, useEffect, useState } from 'react';
import type { Session, VehicleSafetyHold, productClient } from '@bthwani/api-client';
import {
  Badge,
  Banner,
  Body,
  Button,
  Card,
  Row,
  SectionTitle,
  SkeletonCard,
  Stack,
} from '@bthwani/ui-expo/components';

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
};

export function VehicleSafetyHoldsPanel({ client, session }: Props) {
  const [holds, setHolds] = useState<VehicleSafetyHold[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      setHolds(await client.captainVehicleSafetyHolds(session));
    } catch {
      setError('تعذّر تحميل حالة سلامة المركبة.');
    } finally {
      setLoading(false);
    }
  }, [client, session]);

  useEffect(() => {
    void load();
  }, [load]);

  const activeHold = holds.find((h) => h.active) ?? null;
  const pastHolds = holds.filter((h) => !h.active);

  return (
    <Card padding="lg" gap="md" testID="captain-vehicle-safety-holds">
      <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
        <SectionTitle>حالة سلامة المركبة للتوزيع</SectionTitle>
        <Badge tone={activeHold ? 'danger' : 'success'}>
          {activeHold ? 'موقوفة بقرار سلامة' : 'لا يوجد إيقاف سلامة'}
        </Badge>
      </Row>
      {loading ? (
        <SkeletonCard lines={2} />
      ) : error ? (
        <Stack gap="sm">
          <Banner tone="warning" role="alert">{error}</Banner>
          <Button variant="ghost" compact onPress={() => void load()}>إعادة المحاولة</Button>
        </Stack>
      ) : activeHold ? (
        <Stack gap="sm">
          <Banner tone="warning" role="alert">
            {`تم إيقاف هذه المركبة مؤقتًا عن استلام التكليفات الجديدة. حسابك ككابتن يظل نشطًا ومستقلًا، وتستمر العهد القائمة بأمان.`}
          </Banner>
          <Body emphasis="strong">{`السبب: ${activeHold.reason}`}</Body>
          <Body>{`شروط إعادة التفعيل: ${activeHold.returnConditions}`}</Body>
          <Body size="caption" color="muted">
            {`المركبة المسجلة وقت القرار: ${activeHold.makeModel} (${activeHold.plateNumber}) — نسخة #${activeHold.placedVehicleRevision}`}
          </Body>
          <Button variant="ghost" compact onPress={() => void load()}>تحديث إيقافات السلامة</Button>
        </Stack>
      ) : (
        <Stack gap="sm">
          <Body color="muted">
            لا يوجد حاليًا قرار سلامة يمنع توزيع الطلبات على هذه المركبة. تذكيرات الصيانة الشخصية لا تؤثر على الأهلية.
          </Body>
          <Button variant="ghost" compact onPress={() => void load()}>تحديث إيقافات السلامة</Button>
        </Stack>
      )}
      {pastHolds.length > 0 ? (
        <Stack gap="xs">
          <Body emphasis="strong">سجل إيقافات السلامة السابقة</Body>
          {pastHolds.slice(0, 5).map((item) => (
            <Card key={item.id} padding="sm" gap="xs">
              <Body>{`السبب: ${item.reason}`}</Body>
              {item.releaseNote ? (
                <Body size="caption" color="muted">{`ملاحظة الرفع: ${item.releaseNote}`}</Body>
              ) : null}
            </Card>
          ))}
        </Stack>
      ) : null}
    </Card>
  );
}
