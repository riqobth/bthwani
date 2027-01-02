import { useEffect, useRef, useState } from 'react';
import { Modal, Platform, View } from 'react-native';
import { useReducedMotion } from 'react-native-reanimated';
import type { PublicDiscoveryReel } from '@bthwani/api-client';
import { Banner, Body, Button, Row, Stack } from '@bthwani/ui/components';
import { useDesignTheme } from '@bthwani/ui/theme';
import { NativeReelPlayer } from './NativeReelPlayer';

interface ReelViewerModalProps {
  reels: PublicDiscoveryReel[];
  index: number;
  videoUrl: (id: number, digest: string) => string;
  coverUrl: (id: number, digest: string) => string;
  onIndexChange: (nextIndex: number) => void;
  onClose: () => void;
  onOpenDestination: (reel: PublicDiscoveryReel) => void;
}

const targetActionLabels: Record<PublicDiscoveryReel['targetType'], string> = {
  store: 'فتح المتجر',
  product: 'عرض المنتج',
  offer: 'عرض العرض',
  reservation_offer: 'تفاصيل عرض الحجز',
};

export function ReelViewerModal({
  reels,
  index,
  videoUrl,
  coverUrl,
  onIndexChange,
  onClose,
  onOpenDestination,
}: ReelViewerModalProps) {
  const theme = useDesignTheme();
  const reduceMotion = useReducedMotion();
  const [mediaErrorKey, setMediaErrorKey] = useState<string | null>(null);
  const touchStartY = useRef<number | null>(null);
  const reel = reels[index];
  const reelKey = reel ? `${reel.id}-${reel.videoSha256}` : null;
  const mediaError = reelKey !== null && mediaErrorKey === reelKey;

  // Keyboard navigation on Web.
  useEffect(() => {
    if (Platform.OS !== 'web' || !reel) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') onClose();
      else if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
        const target = event.target;
        if (target instanceof HTMLElement && target.closest('button,input,select,textarea,video,[contenteditable="true"],[role="slider"]')) return;
        if (event.key === 'ArrowDown' && index < reels.length - 1) onIndexChange(index + 1);
        else if (event.key === 'ArrowUp' && index > 0) onIndexChange(index - 1);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [index, onClose, onIndexChange, reel, reels.length]);

  if (!reel) return null;

  const canPrev = index > 0;
  const canNext = index < reels.length - 1;
  const src = videoUrl(reel.id, reel.videoSha256);
  const poster = reel.coverSha256 ? coverUrl(reel.id, reel.coverSha256) : undefined;

  return (
    <Modal visible transparent={false} presentationStyle="fullScreen"
      animationType={reduceMotion ? 'none' : 'fade'} onRequestClose={onClose}>
      <View style={{flex:1,backgroundColor:theme.brand}}
        onTouchStart={e=>{touchStartY.current=e.nativeEvent.pageY}}
        onTouchEnd={e=>{
          if(touchStartY.current===null)return;
          const delta=touchStartY.current-e.nativeEvent.pageY;
          touchStartY.current=null;
          if(delta>70&&canNext)onIndexChange(index+1);
          else if(delta< -70&&canPrev)onIndexChange(index-1);
        }}>
        <View style={{position:'absolute',top:0,bottom:0,left:0,right:0}}>
          {Platform.OS==='web'&&!mediaError?(
            // biome-ignore lint/a11y/useMediaCaption: uploaded reels have no caption track in the content contract
            <video key={reelKey??undefined} src={src} poster={poster} controls playsInline autoPlay
              aria-label={reel.title} onError={()=>setMediaErrorKey(reelKey)}
              style={{width:'100%',height:'100%',objectFit:'contain',background:theme.brand}}/>
          ):Platform.OS!=='web'?(
            <NativeReelPlayer key={reelKey??undefined} source={src} title={reel.title}/>
          ):(
            <View style={{flex:1,justifyContent:'center',padding:24}}>
              <Banner tone="warning">تعذّر تشغيل الفيديو حاليًا. يمكنك فتح الوجهة المرتبطة.</Banner>
            </View>
          )}
        </View>
        <View pointerEvents="box-none" style={{position:'absolute',top:0,left:0,right:0,padding:16}}>
          <Row justifyContent="space-between" alignItems="center">
            <Button variant="secondary" compact onPress={onClose}>إغلاق</Button>
            <Body color="onBrand">{index+1} / {reels.length}</Body>
          </Row>
        </View>
        <View pointerEvents="box-none" style={{position:'absolute',bottom:0,left:0,right:0,padding:16,
          backgroundColor:theme.overlay,gap:8}}>
          <Body color="onBrand" emphasis="strong">{reel.title}</Body>
          {reel.storeName?<Body color="onBrand">{reel.storeName}</Body>:null}
          <Row gap="sm" flexWrap="wrap">
            <Button variant="primary" onPress={()=>onOpenDestination(reel)}>{targetActionLabels[reel.targetType]}</Button>
            {canPrev?<Button compact variant="secondary" onPress={()=>onIndexChange(index-1)}>السابق</Button>:null}
            {canNext?<Button compact variant="secondary" onPress={()=>onIndexChange(index+1)}>التالي</Button>:null}
          </Row>
        </View>
      </View>
    </Modal>
  );
}
