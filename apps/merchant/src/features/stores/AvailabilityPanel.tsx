import { useEffect, useRef, useState, type ReactNode } from 'react';
import { View } from 'react-native';
import { Badge, Banner, Body, Button, Card, Field, Row, SectionTitle, Stack } from '@bthwani/ui-expo/components';
import { MAX_STORE_SERVICE_AREAS, isValidScheduleClosureDates, isValidWeeklyHours, type ActiveServiceArea, type SetStoreAvailabilityInput, type StoreAvailability, type WeeklyHours, type WeeklyHoursPeriod, type Session, type productClient } from '@bthwani/api-client';
import {StoreSchedulePreview} from './StoreSchedulePreview';
import {StoreAreaPreview} from './StoreAreaPreview';
import {StoreCityHoursPolicyPanel} from './StoreCityHoursPolicyPanel';

type EditablePeriod = WeeklyHoursPeriod & { key: number };
type EditableWeeklyHours = EditablePeriod[][];

function toWeeklyHours(hours: EditableWeeklyHours): WeeklyHours {
 return hours.map(day => day.map(({ opensAt, closesAt }) => ({ opensAt, closesAt })));
}

export type AvailabilitySection='operations'|'hours'|'delivery';
function Visible({active,children}:{active:boolean;children:ReactNode}){
 return <View style={{display:active?'flex':'none'}} accessibilityElementsHidden={!active}
  importantForAccessibility={active?'auto':'no-hide-descendants'}>{children}</View>;
}
type Props = {
 client:ReturnType<typeof productClient>|null;
 session:Session|null;
 storeId:number;
 section:AvailabilitySection;
 availability: StoreAvailability;
 activeServiceAreas: ActiveServiceArea[] | null;
 busy: boolean;
 onRetryAreas: () => void;
 onSave: (input: SetStoreAvailabilityInput) => void;
};

export function AvailabilityPanel({ client,session,storeId,section, availability, activeServiceAreas, busy, onRetryAreas, onSave }: Props) {
 const nextPeriodKey = useRef(0);
 const [reason, setReason] = useState(availability.pauseReason);
 const [pickupEnabled, setPickupEnabled] = useState(availability.pickupEnabled);
 const [deliveryEnabled, setDeliveryEnabled] = useState(availability.deliveryEnabled);
 const [storeDeliveryEnabled, setStoreDeliveryEnabled] = useState(availability.storeDeliveryEnabled);
 const [platformDeliveryEnabled, setPlatformDeliveryEnabled] = useState(availability.platformDeliveryEnabled);
 const [scheduleEnabled, setScheduleEnabled] = useState(availability.scheduleEnabled);
 const [weeklyHours, setWeeklyHours] = useState<EditableWeeklyHours>(() => availability.weeklyHours.map(day => day.map(period => ({ ...period, key: nextPeriodKey.current++ }))));
 const [closedDates, setClosedDates] = useState<string[]>(availability.closedDates);
 const [closedDateInput, setClosedDateInput] = useState('');
 const [selectedAreaIds, setSelectedAreaIds] = useState<number[]>(() =>
  availability.serviceAreas.map(area => area.serviceAreaId).sort((left, right) => left - right),
 );
 const [methodWarning, setMethodWarning] = useState('');
 const previous=useRef(availability);
 // Preserve edits in other sections when one section is saved or refreshed.
 useEffect(()=>{
  const old=previous.current;
  if(old===availability)return;
  previous.current=availability;
  const same=(a:unknown,b:unknown)=>JSON.stringify(a)===JSON.stringify(b);
  const sync=<T,>(current:T,before:T,after:T):T=>same(current,before)?after:current;
  setReason(v=>sync(v,old.pauseReason,availability.pauseReason));
  setPickupEnabled(v=>sync(v,old.pickupEnabled,availability.pickupEnabled));
  setDeliveryEnabled(v=>sync(v,old.deliveryEnabled,availability.deliveryEnabled));
  setStoreDeliveryEnabled(v=>sync(v,old.storeDeliveryEnabled,availability.storeDeliveryEnabled));
  setPlatformDeliveryEnabled(v=>sync(v,old.platformDeliveryEnabled,availability.platformDeliveryEnabled));
  setScheduleEnabled(v=>sync(v,old.scheduleEnabled,availability.scheduleEnabled));
  setWeeklyHours(v=>same(toWeeklyHours(v),old.weeklyHours)
   ?availability.weeklyHours.map(day=>day.map(period=>({...period,key:nextPeriodKey.current++}))):v);
  setClosedDates(v=>sync(v,old.closedDates,availability.closedDates));
  setSelectedAreaIds(v=>sync(v,old.serviceAreas.map(a=>a.serviceAreaId).sort((a,b)=>a-b),
   availability.serviceAreas.map(a=>a.serviceAreaId).sort((a,b)=>a-b)));
 },[availability]);


 const savedMethods = {
  pickupEnabled: availability.pickupEnabled,
  deliveryEnabled: availability.deliveryEnabled,
  storeDeliveryEnabled: availability.storeDeliveryEnabled,
  platformDeliveryEnabled: availability.platformDeliveryEnabled,
 };
 const methodsChanged =
  pickupEnabled !== availability.pickupEnabled ||
  deliveryEnabled !== availability.deliveryEnabled ||
  storeDeliveryEnabled !== availability.storeDeliveryEnabled ||
  platformDeliveryEnabled !== availability.platformDeliveryEnabled;
 const configuredHours = toWeeklyHours(weeklyHours);
 const hoursChanged = scheduleEnabled !== availability.scheduleEnabled ||
  JSON.stringify(configuredHours) !== JSON.stringify(availability.weeklyHours);
 const closuresChanged = JSON.stringify(closedDates) !== JSON.stringify(availability.closedDates);
 const savedAreaIds = availability.serviceAreas.map(area => area.serviceAreaId).sort((left, right) => left - right);
 const sortedSelectedAreaIds = [...selectedAreaIds].sort((left, right) => left - right);
 const areasChanged = JSON.stringify(sortedSelectedAreaIds) !== JSON.stringify(savedAreaIds);
 const activeAreaIds = new Set(activeServiceAreas?.map(area => area.serviceAreaId));
 const unavailableSelections = activeServiceAreas===null?[]:selectedAreaIds.filter(id => !activeAreaIds.has(id));
 const areaLimitReached = selectedAreaIds.length >= MAX_STORE_SERVICE_AREAS;
 const hoursValid = isValidWeeklyHours(configuredHours);
 const canAddClosure = !closedDates.includes(closedDateInput) &&
  isValidScheduleClosureDates([...closedDates, closedDateInput].sort((left, right) => left.localeCompare(right, 'en')));
 const dayNames = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];

 function updatePeriod(day: number, index: number, field: 'opensAt' | 'closesAt', value: string) {
  setWeeklyHours(current => current.map((periods, dayIndex) => dayIndex === day
   ? periods.map((period, periodIndex) => periodIndex === index ? { ...period, [field]: value } : period)
   : periods));
 }

 function addPeriod(day: number) {
  const key = nextPeriodKey.current++;
  setWeeklyHours(current => current.map((periods, dayIndex) => dayIndex === day && periods.length < 8
   ? [...periods, { opensAt: '', closesAt: '', key }]
   : periods));
 }

 function removePeriod(day: number, index: number) {
  setWeeklyHours(current => current.map((periods, dayIndex) => dayIndex === day
   ? periods.filter((_, periodIndex) => periodIndex !== index)
   : periods));
 }

 function addClosureDate() {
  if (!canAddClosure) return;
  setClosedDates(current => [...current, closedDateInput].sort((left, right) => left.localeCompare(right, 'en')));
  setClosedDateInput('');
 }

 function togglePickup() {
  const next = !pickupEnabled;
  if (!next && !deliveryEnabled) {
   setMethodWarning('يجب تفعيل طريقة خدمة واحدة على الأقل.');
   return;
  }
  setMethodWarning('');
  setPickupEnabled(next);
 }

 function toggleDelivery() {
  const next = !deliveryEnabled;
  if (!pickupEnabled && !next) {
   setMethodWarning('يجب تفعيل طريقة خدمة واحدة على الأقل.');
   return;
  }
  setMethodWarning('');
  setDeliveryEnabled(next);
 }

 function toggleStoreDelivery() {
  const next = !storeDeliveryEnabled;
  if (deliveryEnabled && !next && !platformDeliveryEnabled) {
   setMethodWarning('يجب تفعيل جهة توصيل واحدة على الأقل عند تفعيل التوصيل.');
   return;
  }
  setMethodWarning('');
  setStoreDeliveryEnabled(next);
 }

 function togglePlatformDelivery() {
  const next = !platformDeliveryEnabled;
  if (deliveryEnabled && !next && !storeDeliveryEnabled) {
   setMethodWarning('يجب تفعيل جهة توصيل واحدة على الأقل عند تفعيل التوصيل.');
   return;
  }
  setMethodWarning('');
  setPlatformDeliveryEnabled(next);
 }

 function toggleServiceArea(areaId: number) {
  setSelectedAreaIds(current => current.includes(areaId)
   ? current.filter(id => id !== areaId)
   : current.length >= MAX_STORE_SERVICE_AREAS ? current : [...current, areaId].sort((left, right) => left - right));
 }

 return (
  <Card gap="md">
   <Visible active={section==='operations'}><Stack gap="md">
   <Row gap="xs" alignItems="center" justifyContent="space-between" flexWrap="wrap">
    <SectionTitle>حالة استقبال الطلبات</SectionTitle>
    <Badge tone={availability.acceptingOrders ? (availability.scheduleEnabled && !availability.openNow ? 'warning' : 'success') : 'warning'}>
     {availability.acceptingOrders ? (availability.scheduleEnabled && !availability.openNow ? 'مفتوح يدويًا / الجدول مغلق' : 'يستقبل الطلبات') : 'متوقف مؤقتًا'}
    </Badge>
   </Row>
   {availability.acceptingOrders ? (
    <>
     <Banner tone={availability.scheduleEnabled && !availability.openNow ? 'warning' : 'success'}>
      {availability.scheduleEnabled && !availability.openNow
       ? 'الاستقبال اليدوي مفتوح، لكن جدول العمل مغلق الآن.'
       : 'المتجر يستقبل الطلبات حاليًا'}
     </Banner>
     <Field
      aria-label="سبب الإيقاف المؤقت (اختياري)"
      placeholder="سبب الإيقاف المؤقت (اختياري)"
      maxLength={200}
      value={reason}
      disabled={busy}
      onChangeText={setReason}
     />
     <Button
      variant="danger"
      disabled={busy}
      onPress={() =>
       onSave({
        acceptingOrders: false,
        pauseReason: reason.trim(),
        ...savedMethods,
        revision: availability.revision,
       })
      }
     >
      إيقاف استقبال الطلبات مؤقتًا
     </Button>
    </>
   ) : (
    <>
     <Banner tone="warning">
      استقبال الطلبات متوقف مؤقتًا
     </Banner>
     {availability.pauseReason ? (
      <Body color="muted">
       السبب الحالي: {availability.pauseReason}
      </Body>
     ) : null}
     <Button
      variant="primary"
      disabled={busy}
      onPress={() =>
       onSave({
        acceptingOrders: true,
        pauseReason: '',
        ...savedMethods,
        revision: availability.revision,
       })
      }
     >
      فتح استقبال الطلبات
     </Button>
    </>
   )}
   </Stack></Visible>
   <Visible active={section==='delivery'}><Stack gap="md">
   <Stack gap="sm" borderTopWidth={1} borderColor="border" padding="sm">
    <Body emphasis="strong">
     طرق الخدمة المتاحة
    </Body>
    <Row gap="sm" flexWrap="wrap">
     <Button
      flex={1}
      compact
      selected={pickupEnabled}
      variant={pickupEnabled ? 'tonal' : 'secondary'}
      disabled={busy}
      onPress={togglePickup}
     >
      الاستلام من المتجر
     </Button>
     <Button
      flex={1}
      compact
      selected={deliveryEnabled}
      variant={deliveryEnabled ? 'tonal' : 'secondary'}
      disabled={busy}
      onPress={toggleDelivery}
     >
      التوصيل
     </Button>
    </Row>
    {deliveryEnabled ? (
     <Stack gap="xs" testID="delivery-source-settings">
      <Body color="muted">جهات التوصيل المفعّلة</Body>
      <Row gap="sm" flexWrap="wrap">
       <Button
        flex={1}
        compact
        selected={platformDeliveryEnabled}
        variant={platformDeliveryEnabled ? 'tonal' : 'secondary'}
        disabled={busy}
        onPress={togglePlatformDelivery}
       >
        كابتن بثواني
       </Button>
       <Button
        flex={1}
        compact
        selected={storeDeliveryEnabled}
        variant={storeDeliveryEnabled ? 'tonal' : 'secondary'}
        disabled={busy}
        onPress={toggleStoreDelivery}
       >
        كابتن المتجر
       </Button>
      </Row>
     </Stack>
    ) : null}
    {methodWarning ? (
     <Banner tone="warning" role="alert">
      {methodWarning}
     </Banner>
    ) : null}
    <Button
     variant="secondary"
     disabled={busy || !methodsChanged}
     onPress={() =>
      onSave({
       acceptingOrders: availability.acceptingOrders,
       pauseReason: availability.acceptingOrders ? '' : availability.pauseReason,
       pickupEnabled,
       deliveryEnabled,
       storeDeliveryEnabled,
       platformDeliveryEnabled,
       revision: availability.revision,
      })
     }
    >
     حفظ طرق الخدمة
    </Button>
   </Stack>
   </Stack></Visible>
   <Visible active={section==='hours'}><Stack gap="md">
   <Stack gap="md" borderTopWidth={1} borderColor="border" padding="sm" testID="weekly-hours-settings">
    <Stack gap="xs">
     <SectionTitle>ساعات العمل الأسبوعية</SectionTitle>
     <Body color="muted">تُحتسب الفترات بتوقيت عدن. أضِف كل فترة ضمن يوم بدايتها حتى إن امتدت إلى اليوم التالي.</Body>
     <Body color={scheduleEnabled ? 'accent' : 'muted'}>
      {scheduleEnabled ? 'الجدول مفعّل ويحدد استقبال الطلبات الجديدة.' : 'الجدول غير مفعّل؛ الساعات المحفوظة لا توقف استقبال الطلبات.'}
     </Body>
     {availability.scheduleEnabled ? (
      <Banner tone={availability.openNow ? 'success' : 'warning'} role="status">
       {availability.openNow ? 'الجدول مفتوح الآن حسب توقيت عدن.' : 'الجدول مغلق الآن؛ لن تُقبل طلبات جديدة حتى بداية فترة العمل.'}
      </Banner>
     ) : null}
    </Stack>
    <Row gap="sm" flexWrap="wrap">
     <Button
      compact
      selected={scheduleEnabled}
      variant={scheduleEnabled ? 'tonal' : 'secondary'}
      disabled={busy}
      onPress={() => setScheduleEnabled(true)}
     >
      تطبيق ساعات العمل
     </Button>
     <Button
      compact
      selected={!scheduleEnabled}
      variant={!scheduleEnabled ? 'tonal' : 'secondary'}
      disabled={busy}
      onPress={() => setScheduleEnabled(false)}
     >
      من دون جدول أسبوعي
     </Button>
    </Row>
    {scheduleEnabled && weeklyHours.every(day => day.length === 0) ? (
     <Banner tone="warning" role="status">لا توجد فترات محفوظة؛ سيبقى المتجر مغلقًا أمام الطلبات الجديدة طوال الأسبوع.</Banner>
    ) : null}
    {dayNames.map((dayName, day) => {
     const periods = weeklyHours[day] ?? [];
     return <Stack key={dayName} gap="sm" padding="sm" radius="control" background="surface" borderWidth={1} borderColor="border" testID={`weekly-hours-day-${day}`}>
      <Row alignItems="center" gap="sm">
       <Body emphasis="strong">{dayName}</Body>
       <Button compact variant="ghost" disabled={busy || periods.length >= 8} onPress={() => addPeriod(day)}>
        إضافة فترة
       </Button>
      </Row>
      {!periods.length ? <Body color="muted">لا تبدأ فترات في هذا اليوم.</Body> : null}
      {periods.map((period, index) => (
       <Stack key={period.key} gap="xs">
        <Row alignItems="center" gap="xs" flexWrap="wrap">
         <Field
          flex={1}
          align="center"
          aria-label={`${dayName} الفترة ${index + 1} وقت الفتح`}
          placeholder="09:00"
          maxLength={5}
          value={period.opensAt}
          disabled={busy}
          onChangeText={value => updatePeriod(day, index, 'opensAt', value)}
         />
         <Body color="muted">إلى</Body>
         <Field
          flex={1}
          align="center"
          aria-label={`${dayName} الفترة ${index + 1} وقت الإغلاق`}
          placeholder="17:00 أو 24:00"
          maxLength={5}
          value={period.closesAt}
          disabled={busy}
          onChangeText={value => updatePeriod(day, index, 'closesAt', value)}
         />
         <Button compact variant="danger" disabled={busy} onPress={() => removePeriod(day, index)}>
          حذف
         </Button>
        </Row>
        {period.closesAt === '24:00' ? <Body color="muted">24:00 تعني نهاية هذا اليوم.</Body> : null}
       </Stack>
      ))}
     </Stack>;
    })}
    {!hoursValid ? <Banner tone="danger" role="alert">أدخل أوقاتًا بصيغة HH:MM، واجعل الفترات غير متداخلة حتى عند امتدادها إلى اليوم التالي.</Banner> : null}
    <Button
     variant="primary"
     disabled={busy || !hoursChanged || !hoursValid}
     onPress={() => onSave({
      acceptingOrders: availability.acceptingOrders,
      pauseReason: availability.acceptingOrders ? '' : availability.pauseReason,
      ...savedMethods,
      scheduleEnabled,
      weeklyHours: configuredHours,
      revision: availability.revision,
     })}
    >
     حفظ ساعات العمل
    </Button>
   </Stack>
   <Stack gap="sm" borderTopWidth={1} borderColor="border" padding="sm" testID="schedule-closure-settings">
    <SectionTitle>إغلاقات استثنائية</SectionTitle>
    <Body color="muted">أضف التواريخ التي سيغلق فيها المتجر. تُحتسب حسب تقويم عدن وتتجاوز الجدول الأسبوعي عند تفعيله.</Body>
    <Row gap="sm" flexWrap="wrap">
     <Field
      flex={1}
      align="center"
      aria-label="تاريخ الإغلاق الاستثنائي بصيغة YYYY-MM-DD"
      placeholder="YYYY-MM-DD"
      maxLength={10}
      value={closedDateInput}
      disabled={busy}
      onChangeText={setClosedDateInput}
     />
     <Button compact variant="secondary" disabled={busy || !canAddClosure} onPress={addClosureDate}>
      إضافة تاريخ
     </Button>
    </Row>
    {closedDateInput && !canAddClosure ? (
     <Banner tone="danger" role="alert">أدخل تاريخًا صحيحًا غير مكرر بصيغة YYYY-MM-DD.</Banner>
    ) : null}
    {closedDates.length ? closedDates.map(date => (
     <Row key={date} alignItems="center" gap="sm" testID={`schedule-closure-${date}`}>
      <Body>{date}</Body>
      <Button compact variant="danger" disabled={busy} onPress={() => setClosedDates(current => current.filter(value => value !== date))}>
       حذف
      </Button>
     </Row>
    )) : <Body color="muted">لا توجد تواريخ إغلاق استثنائية محفوظة.</Body>}
    <Button
     variant="primary"
     disabled={busy || !closuresChanged || !isValidScheduleClosureDates(closedDates)}
     onPress={() => onSave({
      acceptingOrders: availability.acceptingOrders,
      pauseReason: availability.acceptingOrders ? '' : availability.pauseReason,
      ...savedMethods,
      closedDates,
      revision: availability.revision,
     })}
    >
     حفظ تواريخ الإغلاق
    </Button>
   </Stack>
   {section==='hours'&&client?<StoreCityHoursPolicyPanel key={availability.revision} client={client}
    availability={availability} busy={busy} onSave={onSave}/>:null}
   {client&&session?<StoreSchedulePreview client={client} session={session} storeId={storeId}
    revision={availability.revision} scheduleEnabled={scheduleEnabled} weeklyHours={configuredHours}
    closedDates={closedDates} valid={!busy&&hoursValid&&isValidScheduleClosureDates(closedDates)}/>:null}
   </Stack></Visible>
   <Visible active={section==='delivery'}>
   <Stack gap="sm" borderTopWidth={1} borderColor="border" padding="sm" testID="service-areas-settings">
    <SectionTitle>مناطق التوصيل المخدومة</SectionTitle>
    <Body color="muted">تحديد المناطق يعلن نطاق التوصيل المستهدف للمتجر، ولا يُنشئ حدودًا جغرافية أو تفويضًا تلقائيًا للتوصيل.</Body>
    {unavailableSelections.length > 0 ? <Stack gap="xs">
     <Body color="warning">بعض المناطق المختارة غير ظاهرة في القائمة الحالية. أزلها قبل حفظ التعديلات.</Body>
     {unavailableSelections.map(id => <Button key={id} disabled={busy} variant="ghost" onPress={() => toggleServiceArea(id)}>إزالة المنطقة رقم {id}</Button>)}
    </Stack> : null}
    {areaLimitReached && activeServiceAreas!==null ? <Body color="warning">الحد الأقصى {MAX_STORE_SERVICE_AREAS} منطقة. أزل إحدى المناطق لإضافة غيرها.</Body> : null}
    {activeServiceAreas===null ? (
     <Stack gap="xs">
      <Banner tone="warning" role="alert">تعذّر تحميل قائمة مناطق الخدمة.</Banner>
      {availability.serviceAreas.map(area=><Body key={area.serviceAreaId}>محفوظة: {area.cityName} — {area.serviceAreaName}</Body>)}
      <Button variant="ghost" disabled={busy} onPress={onRetryAreas}>إعادة تحميل مناطق الخدمة</Button>
     </Stack>
    ) : !activeServiceAreas.length ? (
     <Body color="muted">لا توجد مناطق خدمة مفعّلة من التشغيل حاليًا.</Body>
    ) : (
     <Row gap="sm" flexWrap="wrap" testID="service-area-choices">
      {activeServiceAreas.map(area => {
       const selected = selectedAreaIds.includes(area.serviceAreaId);
       return (
        <Button
         key={area.serviceAreaId}
         compact
         selected={selected}
         variant={selected ? 'tonal' : 'secondary'}
         disabled={busy || (!selected && areaLimitReached)}
         onPress={() => toggleServiceArea(area.serviceAreaId)}
        >
         {`${area.cityName} — ${area.serviceAreaName}`}
        </Button>
       );
      })}
     </Row>
    )}
    <Button
     variant="primary"
     disabled={busy || activeServiceAreas===null || !areasChanged || unavailableSelections.length > 0}
     onPress={() => onSave({
      acceptingOrders: availability.acceptingOrders,
      pauseReason: availability.acceptingOrders ? '' : availability.pauseReason,
      ...savedMethods,
      serviceAreaIds: sortedSelectedAreaIds,
      revision: availability.revision,
     })}
    >
     حفظ مناطق التوصيل
    </Button>
    {client&&session&&activeServiceAreas?<StoreAreaPreview client={client} session={session} storeId={storeId}
     revision={availability.revision} areas={activeServiceAreas} selected={sortedSelectedAreaIds}/>:null}
   </Stack>
   </Visible>
  </Card>
 );
}
