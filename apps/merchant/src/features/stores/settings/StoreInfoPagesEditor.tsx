import { useEffect, useState } from 'react';
import { Banner, Body, Button, Card, Field, Row, SectionTitle } from '@bthwani/ui/components';

const pageTabs = [
  ['about', 'عن المتجر'],
  ['returns', 'الإرجاع والاستبدال'],
  ['warranty', 'الضمان'],
  ['faq', 'الأسئلة الشائعة'],
  ['privacy', 'الخصوصية'],
  ['terms', 'شروط الطلب'],
] as const;

type PageKey = (typeof pageTabs)[number][0];
type DraftMap = Partial<Record<PageKey, string>>;

function storageKey(storeId: number) {
  return `bthwani.merchant.store-pages-draft.v1.${storeId}`;
}

function readDrafts(storeId: number): DraftMap {
  try {
    const raw = globalThis.localStorage?.getItem(storageKey(storeId));
    if (!raw) return {};
    const parsed: unknown = JSON.parse(raw);
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed)
      ? (parsed as DraftMap)
      : {};
  } catch {
    return {};
  }
}

export function StoreInfoPagesEditor({ storeId, busy }: { storeId: number; busy: boolean }) {
  const [activeTab, setActiveTab] = useState<PageKey>('about');
  const [drafts, setDrafts] = useState<DraftMap>(() => readDrafts(storeId));
  const [notice, setNotice] = useState('');

  useEffect(() => {
    setDrafts(readDrafts(storeId));
    setNotice('');
  }, [storeId]);

  const currentLabel = pageTabs.find(([key]) => key === activeTab)?.[1] ?? '';
  const value = drafts[activeTab] ?? '';
  const isEmpty = value.trim().length === 0;

  function saveLocal() {
    try {
      globalThis.localStorage?.setItem(storageKey(storeId), JSON.stringify(drafts));
      setNotice(`تم حفظ مسودة «${currentLabel}» محليًا لهذا المتجر.`);
    } catch {
      setNotice('تعذّر حفظ المسودة محليًا في هذا المتصفح.');
    }
  }

  return (
    <Card testID="merchant-store-pages-editor" gap="md">
      <SectionTitle>صفحات المتجر</SectionTitle>
      <Body color="muted">
        جهّز نصوص صفحات متجرك الأساسية محليًا (مسودة فقط). يتطلب النشر العام على صفحة العميل ربطها بخدمة المحتوى المشتركة.
      </Body>
      <Row gap="xs" flexWrap="wrap">
        {pageTabs.map(([key, label]) => {
          const filled = (drafts[key] ?? '').trim().length > 0;
          return (
            <Button
              key={key}
              compact
              selected={activeTab === key}
              variant={activeTab === key ? 'tonal' : 'secondary'}
              disabled={busy}
              onPress={() => {
                setActiveTab(key);
                setNotice('');
              }}
            >
              {filled ? `${label} ✓` : label}
            </Button>
          );
        })}
      </Row>
      {isEmpty ? (
        <Banner tone="warning" role="status">
          صفحة «{currentLabel}» فارغة حاليًا ولن تظهر في نتائج البحث أو للعملاء.
        </Banner>
      ) : null}
      <Field
        label={currentLabel}
        aria-label={`نص صفحة ${currentLabel}`}
        placeholder={`اكتب محتوى صفحة ${currentLabel}…`}
        multiline
        numberOfLines={6}
        value={value}
        disabled={busy}
        onChangeText={(text) => {
          setDrafts((prev) => ({ ...prev, [activeTab]: text }));
          setNotice('');
        }}
      />
      <Body size="caption" color="muted">
        عدد الأحرف: {value.length}
      </Body>
      {notice ? <Banner tone="info">{notice}</Banner> : null}
      <Row gap="sm" flexWrap="wrap">
        <Button variant="primary" disabled={busy} onPress={saveLocal}>
          حفظ المسودة محليًا
        </Button>
        <Button
          variant="ghost"
          disabled={busy || isEmpty}
          onPress={() => {
            setDrafts((prev) => ({ ...prev, [activeTab]: '' }));
            setNotice('');
          }}
        >
          مسح النص
        </Button>
      </Row>
    </Card>
  );
}
