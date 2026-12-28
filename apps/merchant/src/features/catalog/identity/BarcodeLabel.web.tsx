import {Banner,Body,Button,Stack} from '@bthwani/ui/components';
import {themes} from '@bthwani/design-system';
import {sameCatalogOfferIdentity,type OwnerBarcodeLabel} from '@bthwani/api-client';
import {useEffect,useRef,useState} from 'react';
import type {BarcodeLabelProps} from './BarcodeLabel';
import {barcodeLabel,barcodeRuns} from './barcode-label';

type Label=ReturnType<typeof barcodeLabel>;

function printLabel(element:HTMLDivElement){
 const frame=document.createElement('iframe');
 frame.title='طباعة ملصق الباركود';
 frame.style.cssText='position:fixed;width:0;height:0;border:0;right:0;bottom:0';
 document.body.appendChild(frame);
 const doc=frame.contentDocument,view=frame.contentWindow;
 if(!doc||!view){frame.remove();throw Error('Print unavailable')}
 const style=doc.createElement('style');
 style.textContent=`
  body { margin: 0; font-family: Arial, sans-serif; color: #000; background: #fff; }
  .bthwani-barcode-label { box-sizing: border-box; width: 90mm; min-height: 40mm; padding: 4mm 3mm;
   text-align: center; color: #000; background: #fff; break-inside: avoid; border: 0 !important; border-radius: 0 !important; padding: 4mm 3mm !important; }
  .bthwani-barcode-label .label-title { font-size: 12pt; font-weight: bold; }
  .bthwani-barcode-label .label-unit { font-size: 9pt; margin: 1mm 0; }
  .bthwani-barcode-label svg { display: block; width: 50.85mm !important; height: 22.5mm !important; max-width: none !important; margin: 2mm auto 0 !important; }
  .bthwani-barcode-label[data-symbology="ITF-14"] svg { width: 77.5mm !important; height: 36mm !important; }
  .bthwani-barcode-label .label-code { font: 10pt monospace; direction: ltr; }
  .barcode-ink { fill: #000 !important; } .barcode-paper { fill: #fff !important; }
  @page { margin: 5mm; }
 `;
 doc.head.appendChild(style);
 doc.body.appendChild(element.cloneNode(true));
 const cleanup=()=>frame.remove();
 view.addEventListener('afterprint',cleanup,{once:true});
 try{
  element.getBoundingClientRect();
  // Focusing the frame blurs the workspace and triggers its privacy remount.
  view.print();
  setTimeout(cleanup,120000);
 }catch(error){cleanup();throw error}
}

function LabelPreview({label,title,unit,labelRef}:{label:Label;title:string;unit:string;labelRef:React.RefObject<HTMLDivElement|null>}){
 const itf=label.symbology==='ITF-14';
 const height=itf?72:50;
 return <div ref={labelRef} className="bthwani-barcode-label" data-symbology={label.symbology}
  style={{backgroundColor:themes.light.onAction,color:themes.light.text,textAlign:'center',padding:12,borderColor:themes.light.border,borderWidth:1,borderStyle:'solid',borderRadius:8}}>
  <div className="label-title" style={{fontWeight:700}}>{title}</div>
  <div className="label-unit">{unit}</div>
  <svg role="img" aria-label={`باركود ${label.text}`} viewBox={`0 0 ${label.modules.length} ${height}`}
   shapeRendering="crispEdges" style={{display:'block',width:'100%',maxWidth:360,margin:'8px auto 0'}}>
   <rect className="barcode-paper" width={label.modules.length} height={height} fill={themes.light.onAction}/>
   {itf?<><rect className="barcode-ink" width={label.modules.length} height={4} fill={themes.light.text}/>
    <rect className="barcode-ink" y={height-4} width={label.modules.length} height={4} fill={themes.light.text}/></>:null}
   {barcodeRuns(label.modules).map(run=><rect className="barcode-ink" key={run.start} x={run.start} y={itf?4:0}
    width={run.length} height={itf?height-8:height} fill={themes.light.text}/>)}
  </svg>
  <div className="label-code" style={{fontFamily:'monospace'}}>{label.text}</div>
 </div>
}

export function BarcodeLabel({item,access}:BarcodeLabelProps){
 const {client,session,storeId,active}=access;
 const [open,setOpen]=useState(false);
 const [snapshot,setSnapshot]=useState<OwnerBarcodeLabel|null>(null);
 const [loading,setLoading]=useState(false);
 const [message,setMessage]=useState('');
 const generation=useRef(0);
 const labelRef=useRef<HTMLDivElement>(null);
 // Discard the read when the active Store or account changes.
 // biome-ignore lint/correctness/useExhaustiveDependencies: The identity and Store own the preview.
 useEffect(()=>{
  generation.current++;setOpen(false);setSnapshot(null);setLoading(false);setMessage('');
  return ()=>{generation.current++};
 },[client,session,storeId,active,item.id]);
 async function load(){
  if(!active||loading)return;
  const current=++generation.current;
  setOpen(true);setLoading(true);setSnapshot(null);setMessage('');
  try{
   const currentLabel=await client.ownerBarcodeLabel(session,storeId,item.id);
   if(current!==generation.current)return;
   if(!currentLabel.gtin)setMessage('لا يوجد باركود معتمد لهذا الصنف. راجع هوية المنتج في الكتالوج.');
   else setSnapshot(currentLabel);
  }catch{
   if(current===generation.current)setMessage('تعذّر قراءة الباركود. تحقق من صلاحيتك ثم أعد المحاولة.');
  }finally{if(current===generation.current)setLoading(false)}
 }
 function close(){generation.current++;setOpen(false);setSnapshot(null);setLoading(false);setMessage('')}
 async function print(){
  if(!active||loading||!snapshot||!labelRef.current)return;
  const current=++generation.current;
  setLoading(true);setMessage('');
  try{
   const latest=await client.ownerBarcodeLabel(session,storeId,item.id);
   if(current!==generation.current)return;
   if(latest.gtin!==snapshot.gtin||!sameCatalogOfferIdentity(latest.identity,snapshot.identity)){
    setSnapshot(latest.gtin?latest:null);
    setMessage(latest.gtin?'تغيّرت هوية الصنف أو باركوده. راجع المعاينة ثم اطبعها.':
     'لم يعد للصنف باركود معتمد. راجع هوية المنتج في الكتالوج.');
    return;
   }
   if(labelRef.current)printLabel(labelRef.current);
  }catch{
   if(current===generation.current)setMessage('تعذّر التحقق من الباركود أو فتح الطباعة. أعد المحاولة.');
  }finally{if(current===generation.current)setLoading(false)}
 }
 const label=snapshot?barcodeLabel(snapshot.gtin):null;
 return <Stack gap="sm">
  {!open?<Button variant="secondary" disabled={!active} onPress={()=>void load()}>معاينة وطباعة ملصق الباركود</Button>:<>
   {loading?<Body role="status">جارٍ التحقق من الباركود المعتمد.</Body>:null}
   {message?<Banner tone="warning" role="status">{message}</Banner>:null}
   {label&&snapshot?<><Body>معاينة ملصق الصنف أو الرف · {label.symbology}</Body>
    <LabelPreview label={label} title={`${snapshot.identity.title} · ${snapshot.identity.label}`} unit={snapshot.identity.unit} labelRef={labelRef}/>
    <Button disabled={!active||loading} onPress={()=>void print()}>طباعة الملصق</Button></>:null}
   {!loading&&!label?<Button variant="secondary" disabled={!active} onPress={()=>void load()}>إعادة قراءة الباركود</Button>:null}
   <Button variant="ghost" onPress={close}>إغلاق المعاينة</Button>
  </>}
 </Stack>
}
