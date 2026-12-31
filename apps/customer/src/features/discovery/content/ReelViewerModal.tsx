import { useEffect, useRef, useState } from 'react';
import { Modal, Platform, View } from 'react-native';
import { useReducedMotion } from 'react-native-reanimated';
import { spacing } from '@bthwani/design-system';
import type { PublicDiscoveryReel } from '@bthwani/api-client';
import { Badge, Banner, Body, Button, Card, Row, Stack, Title } from '@bthwani/ui/components';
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
    <Modal visible transparent animationType={reduceMotion ? 'none' : 'fade'} onRequestClose={onClose}>
      <View
        style={{
          flex: 1,
          backgroundColor: theme.brand,
          opacity: 0.98,
          justifyContent: 'center',
          alignItems: 'center',
          padding: spacing.lg,
        }}
        onTouchStart={(e) => {
          touchStartY.current = e.nativeEvent.pageY;
        }}
        onTouchEnd={(e) => {
          if (touchStartY.current === null) return;
          const delta = touchStartY.current - e.nativeEvent.pageY;
          touchStartY.current = null;
          if (delta > 50 && canNext) onIndexChange(index + 1);
          else if (delta < -50 && canPrev) onIndexChange(index - 1);
        }}>
        <View style={{ width: '100%', maxWidth: 420, maxHeight: '92%' }}>
          <Card padding="lg" gap="md">
          <Row justifyContent="space-between" alignItems="center" gap="sm">
            <Badge tone="neutral">{`${index + 1} / ${reels.length}`}</Badge>
            <Button compact variant="ghost" onPress={onClose}>
              إغلاق
            </Button>
          </Row>

          <View
            style={{
              width: '100%',
              aspectRatio: 9 / 12,
              maxHeight: 360,
              borderRadius: 12,
              overflow: 'hidden',
              backgroundColor: theme.surface,
              justifyContent: 'center',
              alignItems: 'center',
            }}>
            {Platform.OS === 'web' && !mediaError ? (
              // biome-ignore lint/a11y/useMediaCaption: uploaded Reel captions are not available in the current content contract
              <video
                key={reelKey ?? undefined}
                src={src}
                poster={poster}
                controls
                playsInline
                preload="metadata"
                aria-label={reel.title}
                onError={() => setMediaErrorKey(reelKey)}
                style={{ width: '100%', height: '100%', objectFit: 'cover', background: theme.canvas }}>
              </video>
            ) : Platform.OS !== 'web' ? (
              <NativeReelPlayer key={reelKey ?? undefined} source={src} title={reel.title} />
            ) : (
              <Stack padding="md" gap="sm" alignItems="center">
                <Banner tone="warning">
                  {mediaError
                    ? 'تعذّر تشغيل هذا الفيديو حاليًا. يمكنك فتح الوجهة المرتبطة مباشرة.'
                    : 'يتطلب تشغيل الفيديو مشغّل وسائط متوافقًا. يمكنك فتح الوجهة المرتبطة مباشرة.'}
                </Banner>
              </Stack>
            )}
          </View>

          <Stack gap="xs">
            <Title>{reel.title}</Title>
            {reel.description ? <Body color="muted">{reel.description}</Body> : null}
            {reel.storeName ? <Body emphasis="strong">{reel.storeName}</Body> : null}
          </Stack>

          <Row gap="sm" flexWrap="wrap">
            <Button variant="primary" onPress={() => onOpenDestination(reel)}>
              {targetActionLabels[reel.targetType]}
            </Button>
            {canPrev ? (
              <Button compact variant="secondary" onPress={() => onIndexChange(index - 1)}>
                السابق
              </Button>
            ) : null}
            {canNext ? (
              <Button compact variant="secondary" onPress={() => onIndexChange(index + 1)}>
                التالي
              </Button>
            ) : null}
          </Row>
          </Card>
        </View>
      </View>
    </Modal>
  );
}
