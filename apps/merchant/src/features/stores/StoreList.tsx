import { useMemo } from 'react';
import { Button,H3,Input,Paragraph,YStack } from 'tamagui';
import type { Store } from '../../../../../packages/api-client/src';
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
 return <YStack gap="3" {...(wide?{flex:1}:{})}>
    <H3 text="right">متاجري</H3>
    {stores.length===0&&!busy&&!error?<Paragraph text="right">لا توجد متاجر مصرح بها.</Paragraph>:null}
    {stores.length>0?<YStack gap="2">
     <Input text="right" aria-label="البحث في المتاجر المصرح بها" placeholder="ابحث بالاسم أو المعرف" value={query} onChangeText={onQueryChange} disabled={busy}/>
     {query?<Button disabled={busy} onPress={onClearQuery}>مسح البحث</Button>:null}
     <Paragraph text="right">عرض {visibleStores.length} من {stores.length} متجر</Paragraph>
     {visibleStores.length===0?<Paragraph text="right">لا توجد نتائج مطابقة للبحث.</Paragraph>:null}
    </YStack>:null}
    {visibleStores.map(store=><Button key={store.id} disabled={busy} onPress={()=>onSelect(store.id)}>{store.name}</Button>)}
    </YStack>;
}
