import {Body,Button,ItemTitle,Row,Stack} from '@bthwani/ui-expo/components';
import type {PreviewBanner} from '@bthwani/experience';

export function MarketplaceBanner({banner,onOpen}:{banner:PreviewBanner;onOpen:()=>void}){
  const bg=banner.tone==='highlight'?'highlight':banner.tone==='success'?'successSurface':banner.tone==='info'?'infoSurface':'tint';
  const fg=banner.tone==='highlight'?'onHighlight':banner.tone==='success'?'success':banner.tone==='info'?'info':'accent';
  return <Stack background={bg} borderWidth={1} borderColor="border" radius="card" padding="lg" gap="xs">
   <Row alignItems="center" justifyContent="space-between" gap="md" flexWrap="wrap">
    <Stack flex={1} gap="xxs">
     <ItemTitle color={fg}>{banner.title}</ItemTitle>
     {banner.subtitle?<Body color={fg}>{banner.subtitle}</Body>:null}
    </Stack>
    {banner.targetRoute!=='none'?<Button compact variant={banner.tone==='highlight'?'primary':'tonal'} onPress={onOpen}>
     {banner.ctaLabel||'عرض المزيد'}
    </Button>:null}
   </Row>
  </Stack>;
}
