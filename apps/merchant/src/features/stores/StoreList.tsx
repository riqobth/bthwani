import { useMemo } from 'react';
import { Button,SectionTitle,Field,Body,Stack } from '@bthwani/ui-expo/components';
import type { Store } from '@bthwani/api-client';
import { searchStores } from './store-search';

type Props={
 stores:readonly Store[];
 query:string;
 wide:boolean;
 busy:boolean;
 error:string;
 onQueryChange:(query:string)=>void;
 onClearQuery:()=>void;
 onSelect:(id:number)=>void;
};

export function StoreList({stores,query,wide,busy,error,onQueryChange,onClearQuery,onSelect}:Props){
 const visibleStores=useMemo(()=>searchStores(stores,query),[stores,query]);
 return <Stack gap="md" {...(wide?{flex:1}:{})}>
    <SectionTitle align="right">متاجري</SectionTitle>
    {stores.length===0&&!busy&&!error?<Body align="right">لا توجد متاجر مصرح بها.</Body>:null}
    {stores.length>0?<Stack gap="sm">
     <Field align="right" aria-label="البحث في المتاجر المصرح بها" placeholder="ابحث بالاسم أو المعرف" value={query} onChangeText={onQueryChange} disabled={busy}/>
     {query?<Button disabled={busy} onPress={onClearQuery}>مسح البحث</Button>:null}
     <Body align="right">عرض {visibleStores.length} من {stores.length} متجر</Body>
     {visibleStores.length===0?<Body align="right">لا توجد نتائج مطابقة للبحث.</Body>:null}
    </Stack>:null}
    {visibleStores.map(store=><Button key={store.id} disabled={busy} onPress={()=>onSelect(store.id)}>{store.name}</Button>)}
    </Stack>;
}
