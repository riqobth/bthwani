import { Body, Button, Stack } from '@bthwani/ui-expo/components';
import * as DocumentPicker from 'expo-document-picker';
import { File } from 'expo-file-system';
import { useRef, useState } from 'react';
import { type CatalogDocumentRow, parseCatalogDocument } from './catalog-document';
import { shareCatalogTemplate } from './share-catalog-template';

export function CatalogDocumentImport({ busy, onApply, onClose }: {
  busy: boolean;
  onApply: (row: CatalogDocumentRow) => void;
  onClose: () => void;
}) {
  const [rows, setRows] = useState<(CatalogDocumentRow & { line: number })[]>([]);
  const [selected, setSelected] = useState<CatalogDocumentRow | null>(null);
  const [error, setError] = useState(false);
  const [loading, setLoading] = useState(false);
  const [templateError, setTemplateError] = useState(false);
  const selecting = useRef(false);
  async function select() {
    if (busy || selecting.current) return;
    selecting.current = true;
    setLoading(true);
    setError(false);
    setRows([]);
    setSelected(null);
    try {
      const result = await DocumentPicker.getDocumentAsync({
        type: ['text/csv', 'text/plain', 'application/vnd.ms-excel'],
        copyToCacheDirectory: true, base64: false
      });
      if (result.canceled) return;
      const asset = result.assets[0];
      if (!asset || (asset.size !== undefined && asset.size > 65536)) throw new Error('size');
      let text: string;
      if (asset.file) {
        if (asset.file.size > 65536) throw new Error('size');
        text = await asset.file.text();
      } else {
        const file = new File(asset.uri);
        if (!file.exists || file.size > 65536) throw new Error('size');
        text = await file.text();
      }
      setRows(parseCatalogDocument(text).map((row, index) => ({ ...row, line: index + 2 })));
    } catch {
      setError(true);
    } finally {
      selecting.current = false;
      setLoading(false);
    }
  }
  return <Stack gap="sm">
    <Body align="right">اختر ملف CSV بترميز UTF-8، بحد أقصى 64 كيلوبايت و100 صنف. ترتيب الأعمدة الموضح أدناه، والسعر بالوحدة الصغرى.</Body>
    <Body align="left">title,unit,priceMinor,currency,stockQty</Body>
    <Button disabled={busy || loading} onPress={() => {
      setTemplateError(false);
      void shareCatalogTemplate().catch(() => setTemplateError(true));
    }}>تنزيل أو مشاركة قالب CSV</Button>
    {templateError ? <Body align="right">تعذر فتح القالب على هذا الجهاز. حاول مجددًا.</Body> : null}
    <Button disabled={busy || loading} onPress={() => void select()}>اختيار ملف الأصناف</Button>
    {error ? <Body align="right">تعذر قراءة الملف. تحقق من الحجم والأعمدة والقيم الصحيحة ثم أعد المحاولة.</Body> : null}
    {rows.map(row => <Button key={row.line} disabled={busy || loading}
      onPress={() => setSelected(row)}>اختيار الصف {row.line - 1} — {row.title}</Button>)}
    {selected ? <Stack gap="sm">
      <Body align="right">سيستبدل اختيار {selected.title} بيانات نموذج الصنف الحالي. راجعها قبل إضافة المنتج.</Body>
      <Button disabled={busy || loading} onPress={() => onApply(selected)}>تأكيد تعبئة النموذج</Button>
      <Button onPress={() => setSelected(null)}>إلغاء الاختيار</Button>
    </Stack> : null}
    <Button disabled={loading} onPress={onClose}>إغلاق استيراد المستند</Button>
  </Stack>;
}
