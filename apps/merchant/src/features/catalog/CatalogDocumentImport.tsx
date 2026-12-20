import {formatMoney,normalizeGTIN} from '@bthwani/api-client';
import { Banner, Body, Button, Card, ItemTitle, Stack } from '@bthwani/ui-expo/components';
import * as DocumentPicker from 'expo-document-picker';
import { File } from 'expo-file-system';
import { useEffect,useMemo,useRef, useState } from 'react';
import type { CatalogItem,CreateCatalogItemInput } from '@bthwani/api-client';
import { merchantRequestId,supportsMerchantRequestId } from '../request-id';
import type {catalogBatchSlot} from './catalog-batch-slot';
import { type CatalogDocumentRow, parseCatalogDocument } from './catalog-document';
import {catalogDocumentMatches} from './catalog-document-matches';
import { shareCatalogTemplate } from './share-catalog-template';
import {auditCatalogBarcodes,type BarcodeResult} from './catalog-barcode-audit';
import type {GTINAccess} from './GTINPanel';

export function CatalogDocumentImport({ busy, pending, slot, items, access,onInspect,onApply, onBatch, onClose }: {
  busy: boolean;
  pending: boolean;
  slot:ReturnType<typeof catalogBatchSlot>;
  items:readonly CatalogItem[];
  access:GTINAccess;
  onInspect:(id:number)=>void;
  onApply: (row: CatalogDocumentRow) => void;
  onBatch: (inputs:readonly CreateCatalogItemInput[],confirmed:(input:CreateCatalogItemInput)=>void)=>Promise<'confirmed'|'rejected'|'unknown'>;
  onClose: () => void;
}) {
  const [rows, setRows] = useState<(CatalogDocumentRow & { line: number })[]>([]);
  const [selected, setSelected] = useState<CatalogDocumentRow | null>(null);
  const [error, setError] = useState(false);
  const [loading, setLoading] = useState(false);
  const [templateError, setTemplateError] = useState(false);
  const [marked,setMarked]=useState<Set<number>>(new Set());
  const [reviewed,setReviewed]=useState<Map<number,string>>(new Map());
  const [barcodes,setBarcodes]=useState<Map<string,BarcodeResult>>(new Map());
  const [auditing,setAuditing]=useState(false);
  const generation=useRef(0);
  const {client,session,storeId,active}=access;
  // biome-ignore lint/correctness/useExhaustiveDependencies: Invalidate in-flight Store reads when identity or access changes.
  useEffect(()=>{
    generation.current++;setBarcodes(new Map());setAuditing(false);setMarked(new Set());setSelected(null);setReviewed(new Map());
    return ()=>{generation.current++};
  },[client,session,storeId,active]);
  const codes=useMemo(()=>[...new Set(rows.flatMap(row=>row.gtin?[row.gtin]:[]))],[rows]);
  async function audit(){
    if(!active||busy||auditing)return;
    const current=++generation.current;setAuditing(true);setBarcodes(new Map());
    setMarked(new Set());setSelected(null);setReviewed(new Map());
    const result=await auditCatalogBarcodes(codes,code=>client.findOwnerGTIN(session,storeId,code),()=>generation.current===current);
    if(generation.current===current){setBarcodes(result);setAuditing(false);}
  }
  function barcodeReady(row:CatalogDocumentRow){
    if(!row.gtin)return true;
    const result=barcodes.get(row.gtin);
    return !!result&&result.kind==='found'&&result.ids.length===0;
  }
  const matches=useMemo(()=>catalogDocumentMatches(rows,items),[rows,items]);
  function matchSignature(line:number){
    const match=matches.get(line);
    if(!match)return '';
    const selectedLines=match.otherLines.filter(other=>marked.has(other));
    return match.offerIds.length||selectedLines.length?JSON.stringify([match.offerIds,selectedLines]):'';
  }
  const needsReview=(line:number)=>{const signature=matchSignature(line);return !!signature&&reviewed.get(line)!==signature};
  const unresolved=[...marked].some(needsReview);
  const [saved]=useState(()=>slot?slot.read():'unavailable');
  const [batch,setBatch]=useState<CreateCatalogItemInput[]|null>(()=>saved&&saved!=='unavailable'?saved.commands:null);
  const [completed,setCompleted]=useState(()=>saved&&saved!=='unavailable'?saved.completed:0);
  const [skipped,setSkipped]=useState<number[]>(()=>saved&&saved!=='unavailable'?saved.skipped??[]:[]);
  const [running,setRunning]=useState(false);
  const [outcome,setOutcome]=useState<'confirmed'|'rejected'|'unknown'|null>(null);
  const executing=useRef(false);
  const rejectedIndex=useRef<number|null>(null);
  const progress=useRef(completed);
  const [storageError,setStorageError]=useState(saved==='unavailable');
  const selecting = useRef(false);
  async function select() {
    if (busy || selecting.current) return;
    selecting.current = true;
    generation.current++;setBarcodes(new Map());setAuditing(false);
    setLoading(true);
    setError(false);
    setRows([]);
    setSelected(null);
    setMarked(new Set());
    setReviewed(new Map());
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
      setRows(parseCatalogDocument(text).map((row, index) => {
        if(!row.gtin)return {...row,line:index+2};
        const gtin=normalizeGTIN(row.gtin);
        if(!gtin)throw Error('gtin');
        return {...row,gtin,line:index+2};
      }));
    } catch {
      setError(true);
    } finally {
      selecting.current = false;
      setLoading(false);
    }
  }
  async function importMarked(){
    if(busy||executing.current||!slot||storageError||(!batch&&(pending||!marked.size||unresolved||
      rows.some(row=>marked.has(row.line)&&!!row.gtin)||!supportsMerchantRequestId())))return;
    const commands=batch??rows.filter(row=>marked.has(row.line)).map(({title,unit,priceMinor,currency,stockQty,available})=>({
      requestId:merchantRequestId(),title,unit,priceMinor,currency,stockQty,available
    }));
    if(!batch&&!slot.start(commands)){setStorageError(true);return;}
    executing.current=true;setRunning(true);setBatch(commands);setOutcome(null);
    try{
      const result=await onBatch(commands.slice(progress.current),()=>{
        const next=progress.current+1;
        if(!slot.advance(commands[0]!.requestId,next)){setStorageError(true);throw Error('checkpoint');}
        progress.current=next;setCompleted(next);
      });
      rejectedIndex.current=result==='rejected'?progress.current:null;
      setOutcome(result);
    }catch{setOutcome('unknown')}
    finally{executing.current=false;setRunning(false)}
  }
  function skipRejected(){
    if(outcome!=='rejected'||!batch||!slot||executing.current||busy||rejectedIndex.current!==progress.current)return;
    const index=progress.current;
    if(!slot.skip(batch[0]!.requestId,index)){setStorageError(true);return;}
    rejectedIndex.current=null;
    setSkipped(current=>[...current,index]);
    progress.current=index+1;setCompleted(index+1);setOutcome(null);
  }
  return <Card gap="sm">
    <ItemTitle>استيراد الكتالوج (CSV)</ItemTitle>
    <Body color="muted">اختر ملف CSV بترميز UTF-8، بحد أقصى 64 كيلوبايت و100 صنف. ترتيب الأعمدة الموضح أدناه، والسعر بالوحدة الصغرى.</Body>
    <Body>title,unit,priceMinor,currency,stockQty,available,gtin</Body>
    <Body color="muted">عمودا available وgtin اختياريان. افحص الباركود قبل إعداد صنف منفرد، ثم اربطه من إدارة الباركود بعد الإنشاء.</Body>
    <Button disabled={busy || loading} onPress={() => {
      setTemplateError(false);
      void shareCatalogTemplate().catch(() => setTemplateError(true));
    }}>تنزيل أو مشاركة قالب CSV</Button>
    {templateError ? <Banner tone="warning" role="alert">تعذر فتح القالب على هذا الجهاز. حاول مجددًا.</Banner> : null}
    <Button disabled={busy || loading || pending || !!batch} onPress={() => void select()}>اختيار ملف الأصناف</Button>
    {error ? <Banner tone="warning" role="alert">تعذر قراءة الملف. تحقق من الحجم والأعمدة والقيم الصحيحة ثم أعد المحاولة.</Banner> : null}
    {storageError?<Banner tone="danger" role="alert">تعذر الوصول إلى نقطة استئناف الاستيراد. لم تبدأ أي عمليات إضافية. أعد فتح المستورد للتحقق.</Banner>:null}
    {batch&&!outcome&&completed<batch.length?<Banner tone="info">توجد دفعة محفوظة للاستئناف من الصف التالي.</Banner>:null}
    {!batch&&codes.length>0?<Button disabled={busy||auditing||!active} onPress={()=>void audit()}>{auditing?'جارٍ فحص الباركودات…':'فحص الباركودات في المتجر'}</Button>:null}
    {!batch&&rows.length>0?<Button disabled={busy||pending} onPress={()=>{setSelected(null);setMarked(new Set(rows.filter(barcodeReady).map(row=>row.line)))}}>تحديد جميع الصفوف</Button>:null}
    {!batch?rows.map(row => <Stack key={row.line} gap="xs"><Button disabled={busy || loading || pending||!barcodeReady(row)}
      selected={marked.has(row.line)} variant={marked.has(row.line)?'tonal':'secondary'}
      onPress={()=>{setSelected(null);setMarked(current=>{const next=new Set(current);if(next.has(row.line))next.delete(row.line);else next.add(row.line);return next})}}>
      {row.line - 1} — {row.title} · {row.unit} · {formatMoney(row.priceMinor,row.currency)} · {row.stockQty} · {row.available?'متاح':'متوقف'}
    </Button>
      {row.gtin?<Stack gap="xs">
        <Body>الباركود · {row.gtin}</Body>
        {!barcodes.has(row.gtin)?<Body color="muted">لم يُفحص بعد.</Body>:
         barcodes.get(row.gtin)?.kind==='unavailable'?<Body color="warning">تعذّر الفحص. أعد المحاولة.</Body>:
         barcodeReady(row)?<Body color="success">لا يوجد صنف مرتبط بهذا الباركود في المتجر.</Body>:
         <Body color="warning">الباركود مرتبط بأصناف موجودة. راجعها قبل إنشاء صنف جديد.</Body>}
        {(()=>{const result=barcodes.get(row.gtin!);return result?.kind==='found'?result.ids.map(id=>
          <Button key={id} variant="secondary" disabled={busy||pending} onPress={()=>onInspect(id)}>
            عرض صنف {items.find(item=>item.id===id)?.title??id}
          </Button>):null})()}
      </Stack>:null}
      {marked.has(row.line)&&matchSignature(row.line)?<>
        <Body color="warning">قد يطابق هذا الصف أصنافًا موجودة أو صفوفًا محددة. راجعها قبل إنشاء صنف مستقل.</Body>
        {matches.get(row.line)?.offerIds.slice(0,3).map(id=>{
          const item=items.find(i=>i.id===id);
          return item?<Body key={id}>صنف {id} · {item.title} · {item.unit} · {formatMoney(item.priceMinor,item.currency)} · {item.stockQty}</Body>:null;
        })}
        {(matches.get(row.line)?.offerIds.length??0)>3?<Body>توجد مطابقات إضافية في الكتالوج.</Body>:null}
        {matches.get(row.line)?.otherLines.filter(line=>marked.has(line)).map(line=><Body key={line}>صف مطابق في الملف · {line-1}</Body>)}
        <Button disabled={busy||pending||!needsReview(row.line)} onPress={()=>setReviewed(old=>new Map(old).set(row.line,matchSignature(row.line)))}>
          {needsReview(row.line)?'تأكيد إنشاء صنف مستقل':'تمت مراجعة المطابقة'}
        </Button>
      </>:null}
    </Stack>):null}
    {!batch&&marked.size===1?<Button disabled={busy||pending||unresolved} onPress={()=>setSelected(rows.find(row=>marked.has(row.line))??null)}>تعبئة نموذج صنف واحد</Button>:null}
    {selected&&!batch ? <Stack gap="sm">
      <Body>سيستبدل اختيار {selected.title} بيانات نموذج الصنف الحالي. راجعها قبل إضافة المنتج.</Body>
      {selected.gtin?<Body color="warning">بعد الإنشاء، راجع ربط الباركود {selected.gtin} من إدارة الباركود.</Body>:null}
      <Button disabled={busy || loading || unresolved} onPress={() => {if(!unresolved)onApply(selected)}}>تأكيد تعبئة النموذج</Button>
      <Button onPress={() => setSelected(null)}>إلغاء الاختيار</Button>
    </Stack> : null}
    {(marked.size>0||batch)?<Stack gap="sm">
      <Body>{batch?`تم تأكيد ${completed-skipped.length} من ${batch.length} صنف. تم تجاوز ${skipped.length}.`:`الأصناف المحددة: ${marked.size}`}</Body>
      {batch?.map((row,index)=><Body key={row.requestId} color={index<completed?'success':'text'}>
        {skipped.includes(index)?'تم التجاوز':index<completed?'مؤكد':'بانتظار التأكيد'} · {row.title} · {row.unit} · {row.priceMinor} {row.currency} · {row.stockQty} · {row.available?'متاح':'متوقف'}
      </Body>)}
      {outcome==='unknown'?<Body role="status">تعذر تأكيد الصف التالي. أعد تأكيد الدفعة بالبيانات نفسها قبل المتابعة.</Body>:null}
      {outcome==='rejected'?<Stack gap="sm">
        <Body role="status">رُفض الصف التالي. يمكنك تجاوزه ومتابعة بقية الصفوف. لن يُنشأ هذا الصنف.</Body>
        <Button disabled={busy||running||storageError} onPress={skipRejected}>تجاوز الصف المرفوض</Button>
      </Stack>:null}
      {outcome==='confirmed'||(batch&&completed===batch.length)?<Body role="status">{skipped.length?'انتهت الدفعة مع تجاوز الصفوف المرفوضة.':'اكتملت إضافة الأصناف المحددة.'}</Body>:
       <Button variant="primary" disabled={busy||running||loading||storageError||(!batch&&(pending||unresolved||rows.some(row=>marked.has(row.line)&&!!row.gtin)))||outcome==='rejected'||!supportsMerchantRequestId()}
        onPress={()=>void importMarked()}>{batch?'إعادة تأكيد المتبقي':'إضافة الأصناف المحددة'}</Button>}
    </Stack>:null}
    <Button disabled={loading||running||busy||(!!batch&&pending)} onPress={()=>{
      if(batch&&completed===batch.length)slot?.clear(batch[0]!.requestId);
      onClose();
    }}>إغلاق استيراد المستند</Button>
  </Card>;
}
