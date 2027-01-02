import {useMemo,useRef,useState} from 'react';
import {Platform,ScrollView} from 'react-native';
import {router} from 'expo-router';
import {layout,spacing} from '@bthwani/design-system';
import {
  isDefiniteWriteRejection,
  productClient,
  ServiceError,
  type CaptainJoinReceipt,
  type CaptainJoinVehicleType,
} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,Field,Row,SectionTitle,Stack,Title} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';

const vehicleOptions: {value: CaptainJoinVehicleType; label: string}[] = [
  {value: 'motorcycle', label: 'دراجة نارية'},
  {value: 'car', label: 'سيارة'},
  {value: 'van', label: 'فان / نقل خفيف'},
  {value: 'bicycle', label: 'دراجة هوائية'},
  {value: 'other', label: 'أخرى'},
];

function createRequestId(): string {
  if (typeof globalThis.crypto?.randomUUID === 'function') {
    return globalThis.crypto.randomUUID();
  }
  const bytes = new Uint8Array(16);
  if (typeof globalThis.crypto?.getRandomValues === 'function') {
    globalThis.crypto.getRandomValues(bytes);
  } else {
    for (let i = 0; i < bytes.length; i += 1) bytes[i] = Math.floor(Math.random() * 256);
  }
  bytes[6] = ((bytes[6] ?? 0) & 0x0f) | 0x40;
  bytes[8] = ((bytes[8] ?? 0) & 0x3f) | 0x80;
  const hex = Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

export function CaptainJoinScreen() {
  const theme = useDesignTheme();
  const client = useMemo(() => {
    if (Platform.OS === 'web') {
      return productClient(window.location.origin, window.location.origin, 'browser');
    }
    const api = process.env.EXPO_PUBLIC_API_URL;
    const identity = process.env.EXPO_PUBLIC_IDENTITY_URL;
    return api && identity ? productClient(api, identity, 'native') : null;
  }, []);
  const requestIdRef = useRef<string>(createRequestId());
  const [fullName, setFullName] = useState('');
  const [phone, setPhone] = useState('');
  const [city, setCity] = useState('');
  const [service,setService]=useState<'delivery'|'passenger'>('delivery');
  const [vehicleType, setVehicleType] = useState<CaptainJoinVehicleType>('motorcycle');
  const [experienceNote, setExperienceNote] = useState('');
  const [purposeAcknowledged, setPurposeAcknowledged] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [receipt, setReceipt] = useState<CaptainJoinReceipt | null>(null);

  const canSubmit =
    !busy &&
    !!client &&
    fullName.trim().length >= 2 &&
    phone.trim().length >= 6 &&
    city.trim().length >= 2 &&
    purposeAcknowledged;

  async function handleSubmit() {
    if (!canSubmit || !client) return;
    setBusy(true);
    setError(null);
    try {
      const saved = await client.submitCaptainJoinRequest({
        requestId: requestIdRef.current,
        fullName: fullName.trim(),
        phone: phone.trim(),
        city: city.trim(),
        vehicleType,
        requestedService:service,
        ...(experienceNote.trim() ? {experienceNote: experienceNote.trim()} : {}),
        purposeAcknowledged: true,
      });
      setReceipt(saved);
    } catch (err) {
      if (err instanceof ServiceError && err.status === 400) {
        setError('تحقق من صحة البيانات والموافقة على غرض جمع الطلب.');
      } else if (err instanceof ServiceError && err.status === 409) {
        setError('تم استخدام معرّف هذا الطلب ببيانات مختلفة. ابدأ طلبًا جديدًا.');
      } else if (!isDefiniteWriteRejection(err)) {
        setError('لم تتأكد نتيجة الإرسال. اضغط «إرسال الطلب» مرة أخرى للتحقق بأمان دون تكرار الطلب.');
      } else {
        setError('تعذّر إرسال طلب الانضمام الآن. حاول مرة أخرى.');
      }
    } finally {
      setBusy(false);
    }
  }

  function startNewRequest() {
    requestIdRef.current = createRequestId();
    setFullName('');
    setPhone('');
    setCity('');
    setVehicleType('motorcycle');
    setExperienceNote('');
    setPurposeAcknowledged(false);
    setError(null);
    setReceipt(null);
  }

  return (
    <ScrollView
      style={{flex: 1, backgroundColor: theme.canvas}}
      keyboardShouldPersistTaps="handled"
      contentContainerStyle={{
        paddingHorizontal: spacing.lg,
        paddingTop: spacing.xxl,
        paddingBottom: spacing.page,
      }}>
      <Stack width="100%" maxWidth={layout.mobile.maxContent} alignSelf="center" gap="lg">
        <Stack background="brand" radius="panel" padding="xl" gap="sm">
          <Body color="onBrand" emphasis="wordmark">BTHWANI</Body>
          <Title color="onBrand">طلب الانضمام ككابتن</Title>
          <Body color="onBrandMuted">
            شارك بيانات التواصل الأساسية والمركبة ليراجعها فريق التشغيل.
          </Body>
        </Stack>

        {receipt ? (
          <Card padding="lg" gap="md">
            <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="sm">
              <SectionTitle>تم استلام طلبك بنجاح</SectionTitle>
              <Badge tone="success">مرجع #{receipt.id}</Badge>
            </Row>
            <Banner tone="success">
              بانتظار تواصل فريق التشغيل · لا يمنح هذا الطلب حسابًا أو صلاحية استقبال المهام قبل التحقق من الهوية واعتماد الأهلية.
            </Banner>
            <Stack gap="xs">
              <Body emphasis="strong">الخطوة التالية المصرح بها</Body>
              <Body color="muted">
                سيتواصل معك فريق التشغيل باستخدام البيانات المقدمة لمراجعة الأهلية وتوجيهك لخطوات التحقق من الهوية وتفعيل الحساب.
              </Body>
            </Stack>
            <Stack gap="sm">
              <Button variant="primary" onPress={() => router.replace('/')}>العودة إلى تسجيل الدخول</Button>
              <Button variant="ghost" onPress={startNewRequest}>تقديم طلب آخر</Button>
            </Stack>
          </Card>
        ) : (
          <Card padding="lg" gap="md">
            <Banner tone="warning">
              غرض جمع البيانات: مراجعة طلب الانضمام والتواصل معك فقط. إرسال هذه الاستمارة لا ينشئ حسابًا ولا يمنح دور الكابتن أو صلاحية استقبال المهام.
            </Banner>

            {error ? <Banner tone="warning">{error}</Banner> : null}
            {!client ? <Banner tone="warning">تحقّق من إعدادات الاتصال بالخدمة.</Banner> : null}

            <Field
              label="الاسم الكامل"
              aria-label="الاسم الكامل"
              placeholder="مثال: خالد المنصور"
              value={fullName}
              onChangeText={setFullName}
              disabled={busy}
            />
            <Field
              label="رقم الهاتف"
              aria-label="رقم الهاتف"
              placeholder="مثال: 777000111"
              keyboardType="phone-pad"
              value={phone}
              onChangeText={setPhone}
              disabled={busy}
            />
            <Field
              label="المدينة"
              aria-label="المدينة"
              placeholder="مثال: صنعاء"
              value={city}
              onChangeText={setCity}
              disabled={busy}
            />

            <Stack gap="xs">
              <Body emphasis="strong">النشاط المطلوب</Body>
              <Row gap="xs" flexWrap="wrap">
                {([['delivery','التوصيل والتسوق'],['passenger','نقل الركاب']] as const).map(([value,label])=>
                  <Button key={value} compact selected={service===value} variant={service===value?'primary':'secondary'}
                    disabled={busy} onPress={()=>{setService(value);if(value==='delivery')setVehicleType('motorcycle')}}>{label}</Button>)}
              </Row>
            </Stack>
            <Stack gap="xs">
              <Body emphasis="strong">نوع المركبة</Body>
              <Row gap="xs" flexWrap="wrap">
                {vehicleOptions.filter(option=>service==='passenger'||option.value==='motorcycle').map(option => (
                  <Button
                    key={option.value}
                    compact
                    selected={vehicleType === option.value}
                    variant={vehicleType === option.value ? 'primary' : 'secondary'}
                    disabled={busy}
                    onPress={() => setVehicleType(option.value)}>
                    {option.label}
                  </Button>
                ))}
              </Row>
            </Stack>

            <Field
              label="نبذة عن الخبرة (اختياري)"
              aria-label="نبذة عن الخبرة"
              placeholder="مثال: خبرة سنتين في توصيل الطلبات داخل المدينة"
              value={experienceNote}
              onChangeText={setExperienceNote}
              disabled={busy}
            />

            <Button
              variant={purposeAcknowledged ? 'tonal' : 'secondary'}
              selected={purposeAcknowledged}
              disabled={busy}
              onPress={() => setPurposeAcknowledged(prev => !prev)}>
              {purposeAcknowledged
                ? 'تمت الموافقة على استخدام هذه البيانات لمراجعة طلب الانضمام والتواصل معي'
                : 'أوافق على استخدام هذه البيانات لمراجعة طلب الانضمام والتواصل معي'}
            </Button>

            <Stack gap="sm">
              <Button variant="primary" disabled={!canSubmit} onPress={() => void handleSubmit()}>
                {busy ? 'جارٍ الإرسال…' : 'إرسال طلب الانضمام'}
              </Button>
              <Button variant="ghost" disabled={busy} onPress={() => router.replace('/')}>
                العودة إلى تسجيل الدخول
              </Button>
            </Stack>
          </Card>
        )}
      </Stack>
    </ScrollView>
  );
}
