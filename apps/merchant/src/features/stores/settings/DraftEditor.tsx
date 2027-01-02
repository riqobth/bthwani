import { useEffect, useRef, useState, type ReactNode } from 'react';
import { Switch } from 'react-native';
import { Badge, Banner, Body, Button, Card, Field, Row, SectionTitle, Stack } from '@bthwani/ui/components';
import { AddressLocation } from '@bthwani/ui/address-location';
import { LocationPinPicker } from '@bthwani/ui/location-pin-picker';
import { useDesignTheme } from '@bthwani/ui/theme';
import { parseCoordinatePairInput, type DraftProfile, type DiscoveryCategory, type productClient } from '@bthwani/api-client';
import { canContinueSetup, firstSetupStep, setupSteps, type SetupStep, type StoreActivity } from './store-setup';

const labels: Record<SetupStep, string> = {
 identity: 'الهوية', category: 'النشاط والتصنيف', location: 'التواصل والموقع', review: 'المراجعة',
};

type Props = {
 client: ReturnType<typeof productClient> | null;
 profile: DraftProfile;
 busy: boolean;
 change: (profile: DraftProfile) => void;
 save: (profile: DraftProfile) => Promise<boolean>;
 contact?: ReactNode;
 openOptional?: (section: 'appearance' | 'pages') => void;
};

export function DraftEditor({ client, profile, busy, change, save, contact, openOptional }: Props) {
 const locked = profile.stage !== 'draft';
 const theme = useDesignTheme();
 const [step, setStep] = useState<SetupStep>(() => firstSetupStep(profile));
 const [attempt, setAttempt] = useState(0);
 const [read, setRead] = useState<{client: typeof client; attempt: number; items: DiscoveryCategory[] | null}>();
 const [showContact, setShowContact] = useState(false);
 const [showOptional, setShowOptional] = useState(false);
 const [showPin, setShowPin] = useState(profile.latitude !== null);
 const [latitude, setLatitude] = useState(profile.latitude === null ? '' : String(profile.latitude));
 const [longitude, setLongitude] = useState(profile.longitude === null ? '' : String(profile.longitude));
 const [publishPin, setPublishPin] = useState(false);
 const point = parseCoordinatePairInput(latitude, longitude);
 const [editingReview, setEditingReview] = useState(false);
 const [activityChoice, setActivityChoice] = useState<StoreActivity>();
 const saving = useRef(false);
 const categories = read?.client === client && read.attempt === attempt ? read.items : undefined;
 const activeIds = categories?.map(category => category.id) ?? [];
 const index = setupSteps.indexOf(step);
 const previous = setupSteps[index - 1];

 useEffect(() => {
  if (!client) return;
  let live = true;
  void client.publicDiscoveryCategories().then(items => {
   if (live) setRead({client, attempt, items: items.filter(c => c.active && (c.destination === 'stores' || c.destination === 'reservations'))});
  }, () => { if (live) setRead({client, attempt, items: null}); });
  return () => { live = false; };
 }, [client, attempt, locked]);
 const category = categories?.find(c => c.id === profile.categoryId);
 const activityLabel = category?.destination === 'stores' ? 'التسوق والتوصيل'
  : category?.destination === 'reservations' ? 'العروض والحجوزات' : undefined;

 async function next() {
  if (saving.current || busy || !canContinueSetup(step, profile, activeIds) || point === 'invalid') return;
  saving.current = true;
  try {
   const success = await save(step === 'review' ? {...profile, stage: 'submitted', publishLocation: publishPin} : {...profile, publishLocation: false});
   const following = editingReview ? 'review' : setupSteps[index + 1];
   if (success && following) {
    setStep(following);
    setEditingReview(false);
   }
   if (success && step === 'review') setPublishPin(false);
  } finally { saving.current = false; }
 }

 function selectPin(lat: string, lon: string) {
  setLatitude(lat); setLongitude(lon); setPublishPin(false);
  const pair = parseCoordinatePairInput(lat, lon);
  if (pair !== 'invalid') change({...profile, latitude: pair.lat, longitude: pair.lng, publishLocation: false});
 }

 if (locked) return <Card gap="lg">
  <Row alignItems="center" justifyContent="space-between" flexWrap="wrap">
   <SectionTitle>بيانات المتجر</SectionTitle>
   <Badge tone={profile.stage === 'published' ? 'success' : 'warning'}>
    {profile.stage === 'published' ? 'منشور' : 'بانتظار المراجعة'}
   </Badge>
  </Row>
  <Banner tone={profile.stage === 'published' ? 'success' : 'warning'}>
   {profile.stage === 'published' ? 'بيانات المتجر للعرض فقط.' : 'اسحب الطلب لتعديل البيانات قبل إعادة الإرسال.'}
  </Banner>
  {activityLabel ? <Stack gap="xs"><Body emphasis="strong">النشاط الأساسي</Body><Body>{activityLabel}</Body></Stack> : null}
  {([['name', 'اسم المتجر'], ['city', 'المدينة'], ['address', 'العنوان']] as const)
   .map(([key, label]) => <Stack key={key} gap="xs"><Body emphasis="strong">{label}</Body><Body>{profile[key] || 'غير محدد'}</Body></Stack>)}
  <Stack gap="xs"><Body emphasis="strong">التصنيف</Body><Body>{category?.nameAr ?? (profile.activity || 'غير محدد')}</Body></Stack>
  {profile.stage === 'submitted' ? <Button disabled={busy} onPress={() => save({...profile, stage: 'draft', publishLocation: false})}>سحب طلب المراجعة</Button> : null}
 </Card>;

 const activity = activityChoice ?? (category?.destination === 'stores' || category?.destination === 'reservations' ? category.destination : undefined);
 function chooseActivity(nextActivity: StoreActivity) {
  setActivityChoice(nextActivity);
  if (category?.destination !== nextActivity && profile.categoryId !== null) {
   change({...profile, categoryId: null});
  }
 }
 return <Stack width="100%" maxWidth={760} alignSelf="flex-start">
 <Card gap="lg">
  <Stack gap="xs">
   <Row alignItems="center" justifyContent="space-between" flexWrap="wrap">
    <SectionTitle>إعداد المتجر</SectionTitle>
    <Badge tone="neutral">مسودة</Badge>
   </Row>
   <Body color="muted" role="status">الخطوة {index + 1} من {setupSteps.length} · {labels[step]}</Body>
  </Stack>
  {step === 'identity' ? <Stack gap="xs">
   <Body emphasis="strong">اسم المتجر</Body>
   <Field aria-label="اسم المتجر" value={profile.name} maxLength={100} disabled={busy}
    onChangeText={name => change({...profile, name})}/>
  </Stack> : null}
  {step === 'category' ? <Stack gap="sm">
   <Body emphasis="strong">ما النشاط الأساسي لمتجرك؟</Body>
   <Body color="muted">يحدد النشاط الأدوات التي تظهر بعد موافقة فريق المراجعة.</Body>
   <Button variant="secondary" selected={activity==='stores'} disabled={busy} onPress={()=>chooseActivity('stores')}>التسوق والتوصيل</Button>
   <Button variant="secondary" selected={activity==='reservations'} disabled={busy} onPress={()=>chooseActivity('reservations')}>العروض والحجوزات</Button>
   {categories === null ? <Banner tone="warning">تعذر تحميل التصنيفات.
    <Button variant="secondary" onPress={() => setAttempt(n => n + 1)}>إعادة المحاولة</Button>
   </Banner> : !categories ? <Body role="status">جارٍ تحميل التصنيفات…</Body> :
    categories.length === 0 ? <Banner tone="warning">لا توجد تصنيفات متاحة حاليًا.
     <Button variant="secondary" onPress={() => setAttempt(n => n + 1)}>تحديث التصنيفات</Button>
    </Banner> :
    activity ? <Stack gap="xs">
      <Body emphasis="strong">تصنيف النشاط</Body>
      {!categories.some(c=>c.destination===activity) ? <Body color="muted">لا توجد تصنيفات متاحة لهذا النشاط حاليًا.</Body> : null}
      {categories.filter(c=>c.destination===activity).map(c=><Button key={c.id} variant="secondary" selected={profile.categoryId===c.id}
       disabled={busy} onPress={()=>change({...profile,categoryId:c.id})}>{c.nameAr}</Button>)}
     </Stack> : null}
  </Stack> : null}
  {step === 'location' ? <Stack gap="md">
   <Stack gap="xs"><Body emphasis="strong">المدينة</Body>
    <Field aria-label="المدينة" value={profile.city} maxLength={80} disabled={busy}
     onChangeText={city => {setPublishPin(false); change({...profile, city});}}/>
   </Stack>
   <Stack gap="xs"><Body emphasis="strong">العنوان</Body>
    <Field aria-label="العنوان" value={profile.address} maxLength={240} disabled={busy}
     onChangeText={address => {setPublishPin(false); change({...profile, address});}}/>
    <AddressLocation disabled={busy} expectedCity={profile.city} onApply={address => {setPublishPin(false); change({...profile, address});}}/>
   </Stack>
   <Button variant="ghost" expanded={showPin} disabled={showPin && point === 'invalid'} onPress={() => setShowPin(value => !value)}>
    {showPin ? 'إخفاء تحديد الموقع' : 'تحديد نقطة الموقع اختياريًا'}
   </Button>
   {showPin ? <Stack gap="sm">
    <Body color="muted">حدد نقطة المتجر على الخريطة عند توفرها، أو أدخل الإحداثيات. لن تُنشر دون اختيارك في المراجعة.</Body>
    <LocationPinPicker label="تحديد موقع المتجر على الخريطة" locationKey={`draft-${profile.revision}`}
     latitudeLabel="خط عرض المتجر" longitudeLabel="خط طول المتجر" disabled={busy}
     latitude={latitude} longitude={longitude} onSelect={selectPin}/>
    {point === 'invalid' ? <Body role="alert" color="warning">أدخل إحداثيين صالحين أو احذف النقطة.</Body> : null}
   </Stack> : null}
   {contact ? <Stack gap="sm">
    <Button variant="ghost" expanded={showContact} onPress={() => setShowContact(value => !value)}>
     {showContact ? 'إخفاء أرقام التواصل الاختيارية' : 'إضافة أرقام تواصل اختيارية'}
    </Button>
    {showContact ? contact : null}
   </Stack> : null}
  </Stack> : null}
  {step === 'review' ? <Stack gap="md">
   <Body color="muted">راجع البيانات قبل إرسال المسودة إلى فريق المراجعة.</Body>
   {([
    ['identity', 'اسم المتجر', profile.name],
    ['category', 'النشاط والتصنيف', category ? `${category.destination==='stores'?'التسوق والتوصيل':'العروض والحجوزات'} · ${category.nameAr}` : ''],
    ['location', 'المدينة والعنوان', [profile.city, profile.address].filter(Boolean).join('، ')],
   ] as const).map(([target, label, value]) => <Row key={target} alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
    <Stack gap="xs"><Body emphasis="strong">{label}</Body><Body color={value ? 'text' : 'muted'}>{value || 'غير محدد'}</Body></Stack>
    <Button variant="ghost" compact disabled={busy} aria-label={`تعديل ${label}`} onPress={() => {setPublishPin(false); setEditingReview(true); setStep(target);}}>تعديل</Button>
   </Row>)}
   {profile.latitude !== null && profile.longitude !== null ? <Stack gap="xs">
    <Body emphasis="strong">نقطة الموقع · {profile.latitude}, {profile.longitude}</Body>
    <Row alignItems="center" gap="sm">
     <Stack flex={1} gap="xs"><Body>السماح بنشر نقطة الموقع للعامة</Body>
      <Body color="muted">تظهر النقطة في صفحة المتجر والسوق بعد موافقة المشغّل. اترك الخيار مغلقًا لإبقائها خاصة.</Body>
     </Stack>
     <Switch accessibilityLabel="السماح بنشر نقطة الموقع للعامة" value={publishPin} disabled={busy}
      trackColor={{false: theme.controlBorder, true: theme.accent}} thumbColor={theme.surface} onValueChange={setPublishPin}/>
    </Row>
   </Stack> : null}
   {point === 'invalid' ? <Banner tone="warning">صحح إحداثيات الموقع قبل الإرسال.</Banner> : null}
   {openOptional ? <Stack gap="sm">
    <Button variant="ghost" expanded={showOptional} onPress={() => setShowOptional(value => !value)}>
     {showOptional ? 'إخفاء تحسينات المتجر الاختيارية' : 'تحسينات المتجر الاختيارية'}
    </Button>
    {showOptional ? <>
     <Body color="muted">يمكنك متابعة الإرسال دون إضافة شعار أو نبذة.</Body>
     <Button variant="secondary" onPress={() => openOptional('appearance')}>إدارة شعار المتجر</Button>
     <Button variant="secondary" onPress={() => openOptional('pages')}>تحرير نبذة المتجر</Button>
    </> : null}
   </Stack> : null}
   {categories === null ? <Banner tone="warning">تعذر التحقق من التصنيف.
    <Button variant="secondary" onPress={() => setAttempt(n => n + 1)}>إعادة المحاولة</Button>
   </Banner> : categories && profile.categoryId && !category ?
    <Banner tone="warning">اختر تصنيفًا متاحًا قبل الإرسال.</Banner> : null}
  </Stack> : null}
  <Row gap="sm" flexWrap="wrap">
   <Button variant="primary" disabled={busy || !canContinueSetup(step, profile, activeIds) || point === 'invalid'} onPress={next}>
    {step === 'review' ? 'إرسال للمراجعة' : 'حفظ ومتابعة'}
   </Button>
   {editingReview ? <Button variant="secondary" disabled={busy}
    onPress={() => {setStep('review'); setEditingReview(false);}}>العودة للمراجعة</Button> :
    previous ? <Button variant="secondary" disabled={busy} onPress={() => setStep(previous)}>السابق</Button> : null}
  </Row>
 </Card>
 </Stack>;
}
