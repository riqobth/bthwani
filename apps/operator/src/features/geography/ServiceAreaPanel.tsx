import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Alert, Button, Card, Form, Input, Modal, Popconfirm, Select, Space, Switch, Table, Tag, Typography } from 'antd';
import type { ColumnsType } from 'antd/es/table';
import { ServiceError, type CityOperatingHours, type OperatorServiceArea, type ServiceAreaGeofence, type Session, type WeeklyHours, formatMoney } from '@bthwani/api-client';
import type { productClient } from '@bthwani/api-client';
import { useOperatorScopedAccess } from '../session/useOperatorScopedAccess';
import { GeofenceEditorModal } from './GeofenceEditorModal';

const Body = Typography.Text;

type Props = { client: ReturnType<typeof productClient>; session: Session; onUnauthorized: () => void; onForbidden: () => void };

export function ServiceAreaPanel({ client, session, onUnauthorized, onForbidden }: Props) {
  const { handle: handleScopedError } = useOperatorScopedAccess(client, session, onUnauthorized, onForbidden);
  const [rows, setRows] = useState<OperatorServiceArea[]>([]);
  const [cityHours, setCityHours] = useState<CityOperatingHours[]>([]);
  const [geofences, setGeofences] = useState<ServiceAreaGeofence[]>([]);
  const [geofenceTarget, setGeofenceTarget] = useState<{ serviceAreaId: number; cityId: number; cityName: string; serviceAreaName: string } | null>(null);
  const [hoursModal, setHoursModal] = useState<CityOperatingHours | null>(null);
  const [hoursEnabled, setHoursEnabled] = useState(false);
  const [weekdayOpen, setWeekdayOpen] = useState('07:30');
  const [weekdayClose, setWeekdayClose] = useState('23:59');
  const [fridayOpen, setFridayOpen] = useState('13:30');
  const [fridayClose, setFridayClose] = useState('23:59');
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [cityForm] = Form.useForm<{ name: string; countryCode: string }>();
  const [areaForm] = Form.useForm<{ cityId: number; name: string }>();
  const cities = useMemo(() => [...new Map(rows.map((r) => [r.cityId, { value: r.cityId, label: `${r.cityName} (${r.countryCode})`, active: r.cityActive }])).values()], [rows]);

  // A delayed list must never replace a newer mutation readback, including
  // its error/loading state. Session replacement also invalidates old work.
  const readScope = useRef<{ client: Props['client']; session: Session; sequence: number } | null>(null);
  const load = useCallback(async () => {
    const scope = readScope.current;
    if (!scope || scope.client !== client || scope.session !== session) return;
    const sequence = ++scope.sequence;
    const stillCurrent = () => readScope.current === scope && scope.sequence === sequence;
    setLoading(true); setError(null);
    try {
      const [next, hours, zones] = await Promise.all([
        client.operatorServiceAreas(session),
        client.listCityOperatingHours().catch(() => [] as CityOperatingHours[]),
        client.listServiceAreaGeofences(session).catch(() => [] as ServiceAreaGeofence[]),
      ]);
      if (stillCurrent()) { setRows(next); setCityHours(hours); setGeofences(zones); }
    } catch (e) {
      if (!stillCurrent()) return;
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        setRows([]);
        handleScopedError(e);
        if (e.status === 403) setError('لا تتوفر صلاحية عرض المدن ومناطق الخدمة لهذا الحساب.');
        return;
      }
      setError('تعذر تحميل المدن ومناطق الخدمة.');
    } finally { if (stillCurrent()) setLoading(false); }
  }, [client, session, handleScopedError]);
  useEffect(() => {
    const scope = { client, session, sequence: 0 };
    readScope.current = scope;
    void load();
    return () => { if (readScope.current === scope) readScope.current = null; };
  }, [client, session, load]);

  async function submitCity(value: { name: string; countryCode: string }) {
    setSaving(true); setError(null);
    try { await client.createCity(session, { name: value.name.trim(), countryCode: value.countryCode }); cityForm.resetFields(); await load(); }
    catch (e) { if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) { handleScopedError(e); if (e.status === 403) setError('لا تتوفر صلاحية تعديل المدن لهذا الحساب.'); } else setError(e instanceof ServiceError && e.status === 409 ? 'المدينة موجودة مسبقًا أو تغيرت بياناتها.' : 'تعذر حفظ المدينة. تحقق من الاسم ورمز الدولة.'); }
    finally { setSaving(false); }
  }

  async function submitArea(value: { cityId: number; name: string }) {
    setSaving(true); setError(null);
    try { await client.createServiceArea(session, value.cityId, { name: value.name.trim() }); areaForm.resetFields(['name']); await load(); }
    catch (e) { if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) { handleScopedError(e); if (e.status === 403) setError('لا تتوفر صلاحية تعديل مناطق الخدمة لهذا الحساب.'); } else setError(e instanceof ServiceError && e.status === 409 ? 'منطقة بهذا الاسم موجودة مسبقًا.' : 'تعذر حفظ منطقة الخدمة.'); }
    finally { setSaving(false); }
  }

  async function toggleArea(row: OperatorServiceArea) {
    if (!row.serviceAreaId || row.serviceAreaName == null || row.serviceAreaActive == null || row.serviceAreaRevision == null) return;
    setSaving(true); setError(null);
    try { await client.updateServiceArea(session, row.serviceAreaId, { name: row.serviceAreaName, active: !row.serviceAreaActive, revision: row.serviceAreaRevision }); await load(); }
    catch (e) { if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) { handleScopedError(e); if (e.status === 403) setError('لا تتوفر صلاحية تعديل مناطق الخدمة لهذا الحساب.'); } else setError(e instanceof ServiceError && e.status === 409 ? 'تغير السجل. حدّث القائمة ثم أعد المحاولة.' : 'تعذر تحديث منطقة الخدمة.'); }
    finally { setSaving(false); }
  }

  async function toggleCity(row: OperatorServiceArea) {
    setSaving(true); setError(null);
    try {
      await client.updateCity(session, row.cityId, { name: row.cityName, countryCode: row.countryCode, active: !row.cityActive, revision: row.cityRevision });
      await load();
    } catch (e) {
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        handleScopedError(e);
        if (e.status === 403) setError('لا تتوفر صلاحية تعديل المدن لهذا الحساب.');
      }
      else setError(e instanceof ServiceError && e.status === 409 ? 'تغير سجل المدينة أو يوجد اسم مكرر. حدّث القائمة ثم أعد المحاولة.' : 'تعذر تحديث المدينة.');
    } finally { setSaving(false); }
  }

  function geographyToggle(kind:'city'|'area',row:OperatorServiceArea) {
    const city=kind==='city';
    const active=city?row.cityActive:row.serviceAreaActive;
    const name=city?row.cityName:row.serviceAreaName;
    const action=()=>city?toggleCity(row):toggleArea(row);
    const disabled=saving||loading||(!city&&!row.cityActive);
    if(!active)return <Button size="small" disabled={disabled} onClick={()=>void action()}>{city?'تفعيل المدينة':'تفعيل'}</Button>;
    return <Popconfirm key={city?row.cityRevision:row.serviceAreaRevision}
      title={`إيقاف ${city?'مدينة':'منطقة'} ${name}؟`}
      description={city?'يوقف أهلية مناطق هذه المدينة للطلبات الجديدة، مع حفظ الفروع والعناوين والطلبات القائمة.':'يوقف أهلية هذه المنطقة للطلبات الجديدة، مع حفظ الفروع والعناوين والطلبات القائمة.'}
      disabled={disabled} onConfirm={action} okText="تأكيد الإيقاف" cancelText="رجوع">
      <Button size="small" disabled={disabled} danger>{city?'إيقاف المدينة':'إيقاف'}</Button>
    </Popconfirm>;
  }

  function openCityHours(row: OperatorServiceArea) {
    const existing = cityHours.find((h) => h.cityId === row.cityId);
    const weekday = existing?.weeklyHours?.[0]?.[0];
    const friday = existing?.weeklyHours?.[5]?.[0];
    setHoursEnabled(existing?.scheduleEnabled ?? false);
    setWeekdayOpen(weekday?.opensAt ?? '07:30');
    setWeekdayClose(weekday?.closesAt ?? '23:59');
    setFridayOpen(friday?.opensAt ?? '13:30');
    setFridayClose(friday?.closesAt ?? '23:59');
    setHoursModal(existing ?? {
      cityId: row.cityId,
      countryCode: row.countryCode,
      cityName: row.cityName,
      scheduleEnabled: false,
      openNow: true,
      timeZone: 'Asia/Aden',
      weeklyHours: [[], [], [], [], [], [], []],
      revision: '1',
    });
  }

  async function saveCityHours() {
    if (!hoursModal) return;
    const weeklyHours: WeeklyHours = [0, 1, 2, 3, 4, 5, 6].map((day) =>
      day === 5
        ? [{ opensAt: fridayOpen.trim(), closesAt: fridayClose.trim() }]
        : [{ opensAt: weekdayOpen.trim(), closesAt: weekdayClose.trim() }],
    );
    setSaving(true); setError(null);
    try {
      await client.setCityOperatingHours(session, hoursModal.cityId, {
        scheduleEnabled: hoursEnabled,
        weeklyHours,
        expectedRevision: cityHours.some((h) => h.cityId === hoursModal.cityId) ? hoursModal.revision : undefined,
      });
      setHoursModal(null);
      await load();
    } catch (e) {
      if (e instanceof ServiceError && (e.status === 401 || e.status === 403)) {
        handleScopedError(e);
      } else {
        setError(e instanceof ServiceError && e.status === 409 ? 'تغير جدول دوام المدينة. حدّث القائمة وحاول مجددًا.' : 'تعذر حفظ أوقات دوام المدينة. تحقق من صيغة الوقت (HH:MM).');
      }
    } finally { setSaving(false); }
  }

  const columns: ColumnsType<OperatorServiceArea> = [
    { title: 'الدولة', dataIndex: 'countryCode', width: 100 },
    { title: 'المدينة', dataIndex: 'cityName', render: (name: string, row) => {
      const hours = cityHours.find((h) => h.cityId === row.cityId);
      const isFirst = rows.find((candidate) => candidate.cityId === row.cityId)?.serviceAreaId === row.serviceAreaId;
      return <Space wrap><Body>{name}</Body><Tag color={row.cityActive ? 'success' : 'default'}>{row.cityActive ? 'نشطة' : 'موقوفة'}</Tag>{hours?.scheduleEnabled ? <Tag color={hours.openNow ? 'success' : 'warning'}>{hours.openNow ? 'مفتوح الآن' : 'مغلق الآن'}</Tag> : null}{isFirst ? geographyToggle('city',row) : null}{isFirst ? <Button size="small" onClick={() => openCityHours(row)}>دوام المدينة</Button> : null}</Space>;
    } },
    { title: 'منطقة الخدمة', dataIndex: 'serviceAreaName', render: (name: string | null, row) => name == null ? <Body type="secondary">لا توجد مناطق بعد</Body> : <Space><Body>{name}</Body><Tag color={row.serviceAreaActive ? 'success' : 'default'}>{row.serviceAreaActive ? 'نشطة' : 'موقوفة'}</Tag></Space> },
    { title: 'السياج والأجر', key: 'geofence', render: (_, row) => {
      if (!row.serviceAreaId) return null;
      const gf = geofences.find((g) => g.serviceAreaId === row.serviceAreaId);
      if (!gf) return <Tag color="default">نص فقط</Tag>;
      return <Space wrap size="small"><Tag color="processing">{gf.geometryKind === 'circle' ? `دائرة ${gf.radiusMeters}م` : `مضلع (${gf.polygonPoints?.length ?? 0})`}</Tag><Body>{formatMoney(gf.baseFeeMinor, gf.currency)}</Body></Space>;
    } },
    { title: 'الإجراء', key: 'action', render: (_, row) => {
      const areaId = row.serviceAreaId;
      const areaName = row.serviceAreaName;
      if (!areaId || areaName == null || row.serviceAreaActive == null) return null;
      return <Space wrap size="small">{geographyToggle('area',row)}<Button size="small" onClick={() => setGeofenceTarget({ serviceAreaId: areaId, cityId: row.cityId, cityName: row.cityName, serviceAreaName: areaName })}>السياج والأجر</Button></Space>;
    } },
  ];

  return <div style={{display:"flex",flexDirection:"column",gap:20,minWidth:0}}>
    <Alert type="info" showIcon message="إدارة المدن ومناطق الخدمة" description="تستخدم المتاجر والفروع وعناوين العملاء هذه المناطق للتحقق من الأهلية. الاسم وحده لا يثبت حدودًا جغرافية أو تغطية فعلية." />
    {error ? <Alert type="error" showIcon message={error} /> : null}
    <Card title="إضافة مدينة موثقة تشغيليًا">
      <Form form={cityForm} className="operator-form-grid" layout="vertical" onFinish={(v) => void submitCity(v)}>
        <Form.Item label="اسم المدينة" name="name" rules={[{ required: true, whitespace: true, max: 100 }]}><Input aria-label="اسم المدينة" placeholder="اسم المدينة" /></Form.Item>
        <Form.Item label="رمز الدولة" name="countryCode" rules={[{ required: true, pattern: /^[A-Z]{2}$/, message: 'استخدم رمز دولة من حرفين كبيرين' }]}><Input aria-label="رمز الدولة" placeholder="رمز الدولة مثل YE" maxLength={2} style={{ width: 150 }} /></Form.Item>
        <Button type="primary" htmlType="submit" loading={saving}>إضافة المدينة</Button>
      </Form>
    </Card>
    <Card title="إضافة منطقة مُسماة">
      <Form form={areaForm} className="operator-form-grid" layout="vertical" onFinish={(v) => void submitArea(v)}>
        <Form.Item label="المدينة" name="cityId" rules={[{ required: true }]}><Select aria-label="المدينة" placeholder="اختر مدينة نشطة" showSearch optionFilterProp="label" virtual={false} options={cities.filter((c) => c.active)} style={{ width: "100%" }} /></Form.Item>
        <Form.Item label="اسم المنطقة" name="name" rules={[{ required: true, whitespace: true, max: 100 }]}><Input aria-label="اسم المنطقة" placeholder="اسم المنطقة" /></Form.Item>
        <Button type="primary" htmlType="submit" loading={saving} disabled={!cities.some((c) => c.active)}>إضافة المنطقة</Button>
      </Form>
    </Card>
    <Table scroll={{x:"max-content"}} rowKey={(row) => `${row.cityId}:${row.serviceAreaId ?? 'city'}`} columns={columns} dataSource={rows} loading={loading} pagination={{ pageSize: 10 }} locale={{ emptyText: 'لا توجد مدن. أضف مدينة بعد التحقق من مصدرها.' }} />
    <Button onClick={() => void load()} loading={loading}>تحديث القائمة</Button>
    <Modal open={!!hoursModal} title={hoursModal ? `أوقات دوام ${hoursModal.cityName} (توقيت اليمن)` : ''} okText="حفظ الدوام" cancelText="إغلاق" confirmLoading={saving} onOk={() => void saveCityHours()} onCancel={() => setHoursModal(null)}>
      <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
        <Space><Switch checked={hoursEnabled} onChange={setHoursEnabled} /><Body>تفعيل جدول دوام المنصة لهذه المدينة</Body></Space>
        <Space wrap>
          <Body>السبت–الخميس:</Body>
          <Input aria-label="فتح السبت إلى الخميس" value={weekdayOpen} onChange={(e) => setWeekdayOpen(e.target.value)} style={{ width: 100 }} placeholder="07:30" />
          <Body>إلى</Body>
          <Input aria-label="إغلاق السبت إلى الخميس" value={weekdayClose} onChange={(e) => setWeekdayClose(e.target.value)} style={{ width: 100 }} placeholder="23:59" />
        </Space>
        <Space wrap>
          <Body>الجمعة:</Body>
          <Input aria-label="فتح الجمعة" value={fridayOpen} onChange={(e) => setFridayOpen(e.target.value)} style={{ width: 100 }} placeholder="13:30" />
          <Body>إلى</Body>
          <Input aria-label="إغلاق الجمعة" value={fridayClose} onChange={(e) => setFridayClose(e.target.value)} style={{ width: 100 }} placeholder="23:59" />
        </Space>
      </Space>
    </Modal>
    {geofenceTarget ? (
      <GeofenceEditorModal
        key={`${geofenceTarget.serviceAreaId}:${geofences.find((g) => g.serviceAreaId === geofenceTarget.serviceAreaId)?.revision ?? 'new'}`}
        client={client}
        session={session}
        target={geofenceTarget}
        existing={geofences.find((g) => g.serviceAreaId === geofenceTarget.serviceAreaId) ?? null}
        onSaved={() => { setGeofenceTarget(null); void load(); }}
        onClose={() => setGeofenceTarget(null)}
        onUnauthorized={onUnauthorized}
        onForbidden={onForbidden}
      />
    ) : null}
  </div>;
}
