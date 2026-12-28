import type {StorePage,StorePageKind} from '@bthwani/api-client';
import {useState} from 'react';
import {Body,Button,ItemTitle,Stack} from '../components/primitives';
import {useProductDateTime} from '../date-time/provider';

export const storePageLabels:Record<StorePageKind,string>={
 about:'عن المتجر',returns:'الإرجاع والاستبدال',warranty:'الضمان',
 faq:'الأسئلة الشائعة',privacy:'الخصوصية',terms:'شروط الطلب',
};

export function StorePageContent({page,preview=false}:{page:Pick<StorePage,'kind'|'arabic'|'english'|'effectiveAt'>;preview?:boolean}) {
 const date=useProductDateTime();
 const [english,setEnglish]=useState(false);
 return <Stack gap="sm">
  <ItemTitle>{storePageLabels[page.kind]}</ItemTitle>
  <Body size="caption" color="muted">{preview?'معاينة المسودة':`ساري من ${date(page.effectiveAt)}`}</Body>
  {page.english?<Button compact variant="ghost" selected={english} onPress={()=>setEnglish(v=>!v)}>
   {english?'عرض العربية':'عرض النص الإنجليزي'}
  </Button>:null}
  <Body>{english&&page.english?page.english:page.arabic}</Body>
 </Stack>;
}
