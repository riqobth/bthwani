import {
  Alert,
  Button,
  Divider,
  Form,
  Input,
  InputNumber,
  Modal,
  Radio,
  Select,
  Space,
  Tag,
  Typography,
} from "antd";
import {
  ServiceError,
  type DeliveryZoneResolution,
  type GeoPoint,
  type ServiceAreaGeofence,
  type Session,
  type SetServiceAreaGeofenceInput,
  type productClient,
  formatMoney,
} from "@bthwani/api-client";
import { useState } from "react";

type TargetArea = {
  serviceAreaId: number;
  cityId: number;
  cityName: string;
  serviceAreaName: string;
};

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  target: TargetArea;
  existing: ServiceAreaGeofence | null;
  onSaved: () => void;
  onClose: () => void;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

type VertexRow = GeoPoint & { key: string };

const defaultPolygon: GeoPoint[] = [
  { lat: 15.34, lng: 44.19 },
  { lat: 15.34, lng: 44.23 },
  { lat: 15.37, lng: 44.21 },
];

function toVertexRows(items: GeoPoint[]): VertexRow[] {
  return items.map((pt, i) => ({ ...pt, key: `v-${i + 1}-${pt.lat}-${pt.lng}` }));
}

export function GeofenceEditorModal({
  client,
  session,
  target,
  existing,
  onSaved,
  onClose,
  onUnauthorized,
  onForbidden,
}: Props) {
  const [kind, setKind] = useState<"circle" | "polygon">(
    existing?.geometryKind ?? "circle",
  );
  const [centerLat, setCenterLat] = useState<number>(
    existing?.centerLat ?? 15.3547,
  );
  const [centerLng, setCenterLng] = useState<number>(
    existing?.centerLng ?? 44.2067,
  );
  const [radiusMeters, setRadiusMeters] = useState<number>(
    existing?.radiusMeters ?? 2500,
  );
  const [points, setPoints] = useState<VertexRow[]>(() =>
    toVertexRows(
      existing?.polygonPoints?.length ? existing.polygonPoints : defaultPolygon,
    ),
  );
  const [baseFeeMinor, setBaseFeeMinor] = useState<number>(
    existing?.baseFeeMinor ?? 500,
  );
  const [currency, setCurrency] = useState<string>(existing?.currency ?? "YER");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const [testLat, setTestLat] = useState<string>(
    String(existing?.centerLat ?? 15.3547),
  );
  const [testLng, setTestLng] = useState<string>(
    String(existing?.centerLng ?? 44.2067),
  );
  const [testing, setTesting] = useState(false);
  const [testResult, setTestResult] = useState<DeliveryZoneResolution | null>(
    null,
  );

  async function save() {
    setSaving(true);
    setError(null);
    const input: SetServiceAreaGeofenceInput =
      kind === "circle"
        ? {
            geometryKind: "circle",
            centerLat,
            centerLng,
            radiusMeters,
            baseFeeMinor,
            currency,
            ...(existing ? { expectedRevision: existing.revision } : {}),
          }
        : {
            geometryKind: "polygon",
            polygonPoints: points.map(({ lat, lng }) => ({ lat, lng })),
            baseFeeMinor,
            currency,
            ...(existing ? { expectedRevision: existing.revision } : {}),
          };
    try {
      await client.setServiceAreaGeofence(session, target.serviceAreaId, input);
      onSaved();
    } catch (err) {
      if (err instanceof ServiceError && err.status === 401) {
        onUnauthorized();
        return;
      }
      if (err instanceof ServiceError && err.status === 403) {
        onForbidden();
        return;
      }
      if (err instanceof ServiceError && err.status === 409) {
        setError("تغير السياج الجغرافي؛ حدّث القائمة وأعد المحاولة.");
        return;
      }
      setError("تحقق من صحة الإحداثيات (ونصف القطر أو رؤوس المضلع) والأجر.");
    } finally {
      setSaving(false);
    }
  }

  async function testPoint() {
    const lat = Number(testLat);
    const lng = Number(testLng);
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
      setError("أدخل إحداثيات رقمية صالحة لاختبار النقطة.");
      return;
    }
    setTesting(true);
    setError(null);
    try {
      const res = await client.resolveDeliveryZone(lat, lng, target.cityId);
      setTestResult(res);
    } catch {
      setError("تعذر اختبار النقطة حاليًا.");
    } finally {
      setTesting(false);
    }
  }

  function updatePoint(key: string, field: "lat" | "lng", value: number) {
    setPoints((prev) =>
      prev.map((pt) => (pt.key === key ? { ...pt, [field]: value } : pt)),
    );
  }

  return (
    <Modal
      open
      title={`السياج الجغرافي والأجر — ${target.serviceAreaName} (${target.cityName})`}
      okText="حفظ السياج والأجر"
      cancelText="إغلاق"
      confirmLoading={saving}
      onOk={() => void save()}
      onCancel={onClose}
      width={620}
    >
      <Space orientation="vertical" size="middle" style={{ width: "100%" }}>
        {error ? <Alert type="warning" showIcon title={error} /> : null}
        <Form layout="vertical">
          <Form.Item label="نوع السياج">
            <Radio.Group
              value={kind}
              onChange={(e) => setKind(e.target.value as "circle" | "polygon")}
            >
              <Radio.Button value="circle">دائرة (مركز + نصف قطر)</Radio.Button>
              <Radio.Button value="polygon">مضلع (رؤوس جغرافية)</Radio.Button>
            </Radio.Group>
          </Form.Item>

          {kind === "circle" ? (
            <Space wrap>
              <Form.Item label="خط العرض (Lat)">
                <InputNumber
                  value={centerLat}
                  min={-90}
                  max={90}
                  step={0.0001}
                  onChange={(v) => setCenterLat(Number(v ?? 0))}
                />
              </Form.Item>
              <Form.Item label="خط الطول (Lng)">
                <InputNumber
                  value={centerLng}
                  min={-180}
                  max={180}
                  step={0.0001}
                  onChange={(v) => setCenterLng(Number(v ?? 0))}
                />
              </Form.Item>
              <Form.Item label="نصف القطر (متر)">
                <InputNumber
                  value={radiusMeters}
                  min={50}
                  max={100000}
                  step={100}
                  onChange={(v) => setRadiusMeters(Number(v ?? 500))}
                />
              </Form.Item>
            </Space>
          ) : (
            <Space orientation="vertical" size="small" style={{ width: "100%" }}>
              <Typography.Text type="secondary">
                رؤوس المضلع (3 نقاط مختلفة على الأقل، حتى 64 نقطة):
              </Typography.Text>
              {points.map((pt, idx) => (
                <Space key={pt.key} wrap>
                  <Typography.Text>#{idx + 1}</Typography.Text>
                  <InputNumber
                    aria-label={`خط عرض النقطة ${idx + 1}`}
                    value={pt.lat}
                    min={-90}
                    max={90}
                    step={0.0001}
                    onChange={(v) => updatePoint(pt.key, "lat", Number(v ?? 0))}
                  />
                  <InputNumber
                    aria-label={`خط طول النقطة ${idx + 1}`}
                    value={pt.lng}
                    min={-180}
                    max={180}
                    step={0.0001}
                    onChange={(v) => updatePoint(pt.key, "lng", Number(v ?? 0))}
                  />
                  <Button
                    danger
                    size="small"
                    disabled={points.length <= 3}
                    onClick={() =>
                      setPoints((prev) => prev.filter((item) => item.key !== pt.key))
                    }
                  >
                    حذف
                  </Button>
                </Space>
              ))}
              <Button
                size="small"
                disabled={points.length >= 64}
                onClick={() =>
                  setPoints((prev) => {
                    const last = prev.at(-1);
                    const lat = (last?.lat ?? 15.35) + 0.01;
                    const lng = (last?.lng ?? 44.2) + 0.01;
                    return [...prev, { key: `v-${Date.now()}-${prev.length + 1}`, lat, lng }];
                  })
                }
              >
                إضافة نقطة
              </Button>
            </Space>
          )}

          <Space wrap style={{ marginTop: 8 }}>
            <Form.Item label="الأجر الأساسي (أصغر وحدة)">
              <InputNumber
                value={baseFeeMinor}
                min={0}
                step={50}
                onChange={(v) => setBaseFeeMinor(Math.max(0, Math.trunc(Number(v ?? 0))))}
              />
            </Form.Item>
            <Form.Item label="العملة">
              <Select
                value={currency}
                style={{ width: 110 }}
                onChange={setCurrency}
                options={[
                  { value: "YER", label: "YER" },
                  { value: "SAR", label: "SAR" },
                  { value: "USD", label: "USD" },
                ]}
              />
            </Form.Item>
          </Space>
        </Form>

        <Divider style={{ margin: "4px 0" }} />
        <Space orientation="vertical" size="small" style={{ width: "100%" }}>
          <Typography.Text strong>اختبار نقطة داخل السياج المحفوظ</Typography.Text>
          <Space wrap>
            <Input
              aria-label="خط عرض الاختبار"
              value={testLat}
              onChange={(e) => setTestLat(e.target.value)}
              style={{ width: 130 }}
              placeholder="Lat"
            />
            <Input
              aria-label="خط طول الاختبار"
              value={testLng}
              onChange={(e) => setTestLng(e.target.value)}
              style={{ width: 130 }}
              placeholder="Lng"
            />
            <Button loading={testing} onClick={() => void testPoint()}>
              اختبار النقطة
            </Button>
          </Space>
          {testResult ? (
            <Alert
              type={testResult.matched ? "success" : "warning"}
              showIcon
              title={
                testResult.matched
                  ? `مطابق لعدد ${testResult.zones.length} منطقة`
                  : "خارج السياج النشط لهذه المدينة"
              }
              description={
                testResult.matched ? (
                  <Space wrap>
                    {testResult.zones.map((z) => (
                      <Tag key={z.serviceAreaId} color="processing">
                        {z.serviceAreaName}: {formatMoney(z.baseFeeMinor, z.currency)}
                      </Tag>
                    ))}
                  </Space>
                ) : null
              }
            />
          ) : null}
        </Space>
      </Space>
    </Modal>
  );
}
