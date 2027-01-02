import { Form, Input, InputNumber, Select } from 'antd';
import type { BannerTone, MerchandisingBanner } from '@bthwani/api-client';

export const bannerToneMeta: Record<BannerTone, string> = {
  accent: 'أساسي (أخضر)',
  highlight: 'مميز (ذهبي)',
  success: 'إيجابي',
  info: 'معلوماتي',
};

export const bannerRouteOptions = [
  { value: 'none', label: 'بدون رابط' },
  { value: 'browse', label: 'تصفح المتاجر' },
  { value: 'parcels', label: 'وصل لي' },
  { value: 'rides', label: 'نقل الركاب' },
  { value: 'market', label: 'السوق المفتوح' },
  { value: 'reservations', label: 'العروض والحجوزات' },
  { value: 'store', label: 'متجر محدد' },
  { value: 'reservation_offer', label: 'عرض حجز محدد' },
];

export function BannerFormFields({
  routeKind,
  placement,
  reservationTargets = [],
  onSearchReservationTargets,
  statusLabel,
  includeArchived = false,
  withPlaceholders = false,
  fixedPlacement = false,
}: {
  routeKind: string | undefined;
  placement: MerchandisingBanner['placement']|undefined;
  reservationTargets?: {value:string;label:string}[];
  onSearchReservationTargets?: (query:string)=>void;
  statusLabel: string;
  includeArchived?: boolean;
  withPlaceholders?: boolean;
  fixedPlacement?: boolean;
}) {
  return (
    <>
      <Form.Item name="title" label="عنوان اللافتة" rules={[{ required: true, message: 'أدخل عنوان اللافتة' }]}>
        <Input maxLength={120} placeholder={withPlaceholders ? 'مثال: عروض نهاية الأسبوع' : undefined} />
      </Form.Item>
      {withPlaceholders&&placement!=='reservations'?<p>يُستخدم العنوان للتعريف باللافتة. بعد إنشاء المسودة يمكنك رفع الصورة ومعاينتها.</p>:null}
      <Form.Item name="subtitle" hidden={placement==='discovery_offers'} label={placement==='reservations'?'وصف مختصر':'وصف احتياطي اختياري'}>
        <Input maxLength={240} placeholder={withPlaceholders ? 'نص احتياطي عند تعذّر عرض الصورة' : undefined} />
      </Form.Item>
      {withPlaceholders ? (
        <div className="operator-form-grid">
          <Form.Item name="ctaLabel" label="نص الزر" hidden={placement!=='reservations'}>
            <Input maxLength={48} placeholder="مثال: تصفح الآن" />
          </Form.Item>
          <BannerGridTail
            routeKind={routeKind}
            placement={placement}
            reservationTargets={reservationTargets}
            onSearchReservationTargets={onSearchReservationTargets}
            statusLabel={statusLabel}
            includeArchived={includeArchived}
            withPlaceholders={withPlaceholders}
            fixedPlacement={fixedPlacement}
          />
        </div>
      ) : (
        <>
          <Form.Item name="ctaLabel" label="نص الزر" hidden={placement!=='reservations'}>
            <Input maxLength={48} />
          </Form.Item>
          <div className="operator-form-grid">
            <BannerGridTail
              routeKind={routeKind}
              placement={placement}
              reservationTargets={reservationTargets}
              onSearchReservationTargets={onSearchReservationTargets}
              statusLabel={statusLabel}
              includeArchived={includeArchived}
              withPlaceholders={withPlaceholders}
              fixedPlacement={fixedPlacement}
            />
          </div>
        </>
      )}
    </>
  );
}

function BannerGridTail({
  routeKind,
  placement,
  reservationTargets,
  onSearchReservationTargets,
  statusLabel,
  includeArchived,
  withPlaceholders,
  fixedPlacement,
}: {
  routeKind: string | undefined;
  placement: MerchandisingBanner['placement']|undefined;
  reservationTargets: {value:string;label:string}[];
  onSearchReservationTargets?: (query:string)=>void;
  statusLabel: string;
  includeArchived: boolean;
  withPlaceholders: boolean;
  fixedPlacement: boolean;
}) {
  return (
    <>
      <Form.Item name="placement" label="موضع اللافتة" hidden={fixedPlacement} rules={[{ required: true }]}>
        <Select options={[{value:'discovery',label:'اكتشاف المتاجر'},{value:'discovery_offers',label:'بنرات عروض التسوق'},{value:'reservations',label:'عروض الحجوزات'}]} />
      </Form.Item>
      <Form.Item name="routeKind" label="الوجهة" rules={[{ required: true }]}>
        <Select options={bannerRouteOptions.filter(option=>placement==='reservations'?['none','reservation_offer'].includes(option.value):placement==='discovery_offers'?option.value==='store':option.value!=='reservation_offer')} />
      </Form.Item>
      {routeKind === 'store' && (placement==='discovery'||placement==='discovery_offers') ? (
        <Form.Item name="storeId" label="رقم المتجر" rules={[{ required: true, message: 'أدخل رقم المتجر' }]}>
          <InputNumber
            min={1}
            precision={0}
            style={{ width: '100%' }}
            placeholder={withPlaceholders ? 'مثال: 1' : undefined}
          />
        </Form.Item>
      ) : null}
      {routeKind==='reservation_offer'&&placement==='reservations'?<Form.Item name="reservationTarget" label="عرض الحجز" rules={[{required:true,message:'اختر عرض حجز منشورًا'}]}>
       <Select showSearch filterOption={false} onSearch={onSearchReservationTargets} options={reservationTargets}
        placeholder="ابحث باسم المتجر أو العرض" notFoundContent="لا توجد عروض متاحة ضمن النتائج"/>
      </Form.Item>:null}
      <Form.Item name="tone" label="النمط البصري" hidden={placement!=='reservations'} rules={[{ required: true }]}>
        <Select options={Object.entries(bannerToneMeta).map(([value, label]) => ({ value, label }))} />
      </Form.Item>
      <Form.Item name="status" label={statusLabel} hidden={withPlaceholders} rules={[{ required: true }]}>
        <Select
          options={[
            { value: 'draft', label: 'مسودة' },
            { value: 'published', label: 'منشورة' },
            ...(includeArchived ? [{ value: 'archived', label: 'مؤرشفة' }] : []),
          ]}
        />
      </Form.Item>
      <Form.Item name="sortOrder" label="الترتيب" rules={[{ required: true }]}>
        <InputNumber min={0} max={10000} />
      </Form.Item>
    </>
  );
}
