import type { WeeklyHoursPeriod } from '@bthwani/api-client';
import { Banner, Body, Button, Field, Row, SectionTitle, Stack } from '@bthwani/ui/components';

export type EditablePeriod = WeeklyHoursPeriod & { key: number };
export type EditableWeeklyHours = EditablePeriod[][];

type Props = {
 subject?: 'offer';
 dayNames: readonly string[];
 weeklyHours: EditableWeeklyHours;
 scheduleEnabled: boolean;
 savedScheduleEnabled: boolean;
 openNow: boolean;
 hoursValid: boolean;
 hoursChanged: boolean;
 busy: boolean;
 onSetScheduleEnabled: (enabled: boolean) => void;
 onAddPeriod: (day: number) => void;
 onUpdatePeriod: (day: number, index: number, field: 'opensAt' | 'closesAt', value: string) => void;
 onRemovePeriod: (day: number, index: number) => void;
 onSave: () => void;
};

export function WeeklyScheduleEditor({
 subject,
 dayNames,
 weeklyHours,
 scheduleEnabled,
 savedScheduleEnabled,
 openNow,
 hoursValid,
 hoursChanged,
 busy,
 onSetScheduleEnabled,
 onAddPeriod,
 onUpdatePeriod,
 onRemovePeriod,
 onSave,
}: Props) {
 return (
  <Stack gap="md" borderTopWidth={1} borderColor="border" padding="sm" testID="weekly-hours-settings">
   <Stack gap="xs">
    <SectionTitle>{subject==='offer'?'ساعات طلب العرض':'ساعات العمل الأسبوعية'}</SectionTitle>
    <Body color="muted">تُحتسب الفترات بتوقيت عدن. أضِف كل فترة ضمن يوم بدايتها حتى إن امتدت إلى اليوم التالي.</Body>
    <Body color={scheduleEnabled ? 'accent' : 'muted'}>
     {scheduleEnabled ? subject==='offer'?'الجدول مفعّل ويحدد أوقات طلب هذا العرض.':'الجدول مفعّل ويحدد استقبال الطلبات الجديدة.' : subject==='offer'?'لا توجد قيود زمنية إضافية لهذا العرض.':'الجدول غير مفعّل؛ الساعات المحفوظة لا توقف استقبال الطلبات.'}
    </Body>
    {savedScheduleEnabled ? (
     <Banner tone={openNow ? 'success' : 'warning'} role="status">
      {openNow ? 'الجدول مفتوح الآن حسب توقيت عدن.' : 'الجدول مغلق الآن؛ لن تُقبل طلبات جديدة حتى بداية الفترة التالية.'}
     </Banner>
    ) : null}
   </Stack>
   <Row gap="sm" flexWrap="wrap">
    <Button
     compact
     selected={scheduleEnabled}
     variant={scheduleEnabled ? 'tonal' : 'secondary'}
     disabled={busy}
     onPress={() => onSetScheduleEnabled(true)}
    >
     {subject==='offer'?'تطبيق ساعات الطلب':'تطبيق ساعات العمل'}
    </Button>
    <Button
     compact
     selected={!scheduleEnabled}
     variant={!scheduleEnabled ? 'tonal' : 'secondary'}
     disabled={busy}
     onPress={() => onSetScheduleEnabled(false)}
    >
     {subject==='offer'?'من دون قيود زمنية للعرض':'من دون جدول أسبوعي'}
    </Button>
   </Row>
   {scheduleEnabled && weeklyHours.every(day => day.length === 0) ? (
    <Banner tone="warning" role="status">{subject==='offer'?'لا توجد فترات؛ لن يُقبل طلب هذا العرض طوال الأسبوع.':'لا توجد فترات محفوظة؛ سيبقى المتجر مغلقًا أمام الطلبات الجديدة طوال الأسبوع.'}</Banner>
   ) : null}
   {(!subject||scheduleEnabled)&&dayNames.map((dayName, day) => {
    const periods = weeklyHours[day] ?? [];
    return (
     <Stack key={dayName} gap="sm" padding="sm" radius="control" background="surface" borderWidth={1} borderColor="border" testID={`weekly-hours-day-${day}`}>
      <Row alignItems="center" gap="sm">
       <Body emphasis="strong">{dayName}</Body>
       <Button compact variant="ghost" disabled={busy || periods.length >= 8} onPress={() => onAddPeriod(day)}>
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
          onChangeText={value => onUpdatePeriod(day, index, 'opensAt', value)}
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
          onChangeText={value => onUpdatePeriod(day, index, 'closesAt', value)}
         />
         <Button compact variant="danger" disabled={busy} onPress={() => onRemovePeriod(day, index)}>
          حذف
         </Button>
        </Row>
        {period.closesAt === '24:00' ? <Body color="muted">24:00 تعني نهاية هذا اليوم.</Body> : null}
       </Stack>
      ))}
     </Stack>
    );
   })}
   {!hoursValid ? <Banner tone="danger" role="alert">أدخل أوقاتًا بصيغة HH:MM، واجعل الفترات غير متداخلة حتى عند امتدادها إلى اليوم التالي.</Banner> : null}
   <Button
    variant="primary"
    disabled={busy || !hoursChanged || !hoursValid}
    onPress={onSave}
   >
    {subject==='offer'?'حفظ ساعات الطلب':'حفظ ساعات العمل'}
   </Button>
  </Stack>
 );
}
