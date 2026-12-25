import {useMemo} from 'react';
import {Pressable} from 'react-native';
import {spacing,radii} from '@bthwani/design-tokens';
import {Button,EmptyState,SearchField,Body,Stack,Title} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import type {Store} from '@bthwani/api-client';
import {searchStores} from './store-search';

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
 const t=useDesignTheme();
 const visibleStores=useMemo(()=>searchStores(stores,query),[stores,query]);
 return <Stack gap="lg">
  <Stack gap="xs">
   <Title>متاجري</Title>
   <Body color="muted">اختر متجراً لعرض طلباته وإدارته.</Body>
  </Stack>
  {stores.length>0?<Stack maxWidth={wide?480:undefined} gap="sm">
   <SearchField accessibilityLabel="البحث في المتاجر المصرح بها" placeholder="ابحث بالاسم أو المعرف" value={query} onChangeText={onQueryChange} disabled={busy}/>
   {query?<Stack alignItems="flex-start"><Button compact variant="ghost" disabled={busy} onPress={onClearQuery}>مسح البحث</Button></Stack>:null}
  </Stack>:null}
  <Stack gap="md">
   <Body color="muted">عرض {visibleStores.length} من {stores.length} متجر</Body>
   {visibleStores.length===0&&!busy&&!error?<EmptyState title={query?'لا توجد نتائج مطابقة للبحث.':'لا توجد متاجر مصرح بها.'}/>:null}
   <Stack flexDirection={wide?'row':'column'} flexWrap="wrap" gap="md">
    {visibleStores.map(store=><Pressable key={store.id} accessibilityRole="button" accessibilityLabel={store.name}
     disabled={busy} onPress={()=>onSelect(store.id)}
     style={({pressed})=>({
      width:wide?260:'100%',minHeight:88,padding:spacing.lg,borderRadius:radii.control,
      backgroundColor:pressed?t.tint:t.surface,borderWidth:1,borderColor:t.border,justifyContent:'center'
     })}>
     <Body emphasis="strong">{store.name}</Body>
     <Body color="muted">معرف المتجر · {store.id}</Body>
    </Pressable>)}
   </Stack>
  </Stack>
 </Stack>;
}
