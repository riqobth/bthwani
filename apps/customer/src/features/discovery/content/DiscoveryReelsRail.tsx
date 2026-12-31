import { useEffect, useState } from 'react';
import { Image, Pressable, ScrollView, View } from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import { spacing } from '@bthwani/design-system';
import type { PublicDiscoveryReel, productClient } from '@bthwani/api-client';
import { Badge, Body, Card, Row, SectionTitle, Stack } from '@bthwani/ui/components';
import { useDesignTheme } from '@bthwani/ui/theme';
import { ReelViewerModal } from './ReelViewerModal';

type Api = ReturnType<typeof productClient>;

interface DiscoveryReelsRailProps {
  api: Api;
  onOpenStore: (storeId: number, itemId?: number) => void;
}

export function DiscoveryReelsRail({ api, onOpenStore }: DiscoveryReelsRailProps) {
  const theme = useDesignTheme();
  const [reels, setReels] = useState<PublicDiscoveryReel[]>([]);
  const [activeIndex, setActiveIndex] = useState<number | null>(null);

  useEffect(() => {
    let live = true;
    void api.listPublishedReels(20).then(
      (rows) => {
        if (live) setReels(rows);
      },
      () => {
        if (live) setReels([]);
      },
    );
    return () => {
      live = false;
    };
  }, [api]);

  if (!reels.length) return null;

  return (
    <Stack gap="sm">
      <Row justifyContent="space-between" alignItems="center">
        <SectionTitle>ريلز الاكتشاف</SectionTitle>
        <Badge tone="neutral">{reels.length}</Badge>
      </Row>
      <ScrollView
        horizontal
        showsHorizontalScrollIndicator={false}
        contentContainerStyle={{ gap: spacing.sm, paddingVertical: spacing.xs }}>
        {reels.map((reel, idx) => (
          <Pressable
            key={reel.id}
            accessibilityRole="button"
            accessibilityLabel={`${reel.coverSha256 ? '' : 'فيديو '}${reel.title} ${reel.storeName || `متجر #${reel.storeId}`}، مشاهدة ريل`}
            onPress={() => setActiveIndex(idx)}>
            <View style={{ width: 168 }}>
              <Card padding="sm" gap="xs">
                <View
                  style={{
                    width: '100%',
                    height: 112,
                    borderRadius: 10,
                    overflow: 'hidden',
                    backgroundColor: theme.brand,
                    justifyContent: 'center',
                    alignItems: 'center',
                  }}>
                  {reel.coverSha256 ? (
                    <Image
                      source={{ uri: api.publishedReelCoverUrl(reel.id, reel.coverSha256) }}
                      style={{ width: '100%', height: '100%' }}
                      resizeMode="cover"
                    />
                  ) : (
                    <View style={{alignItems:'center',gap:spacing.xs}}>
                      <View style={{width:40,height:40,borderRadius:20,borderWidth:1,borderColor:theme.onBrandMuted,
                        alignItems:'center',justifyContent:'center',backgroundColor:theme.brandActive}}>
                        <Feather name="play" size={20} color={theme.onBrand} accessible={false}/>
                      </View>
                      <Body size="caption" color="onBrand" emphasis="strong">مشاهدة الفيديو</Body>
                    </View>
                  )}
                </View>
                <Body emphasis="strong">{reel.title}</Body>
                <Body color="muted">{reel.storeName || `متجر #${reel.storeId}`}</Body>
              </Card>
            </View>
          </Pressable>
        ))}
      </ScrollView>
      {activeIndex !== null ? (
        <ReelViewerModal
          reels={reels}
          index={activeIndex}
          videoUrl={api.publishedReelVideoUrl}
          coverUrl={api.publishedReelCoverUrl}
          onIndexChange={setActiveIndex}
          onClose={() => setActiveIndex(null)}
          onOpenDestination={(reel) => {
            setActiveIndex(null);
            if (reel.targetType === 'offer') onOpenStore(reel.storeId, reel.targetId);
            else onOpenStore(reel.storeId);
          }}
        />
      ) : null}
    </Stack>
  );
}
