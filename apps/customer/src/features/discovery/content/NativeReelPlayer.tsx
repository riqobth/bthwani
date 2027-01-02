import { useEffect, useState } from 'react';
import { VideoView, useVideoPlayer } from 'expo-video';
import { View } from 'react-native';
import { Banner, Body, Button, Stack } from '@bthwani/ui/components';

export function NativeReelPlayer({ source, title }: { source: string; title: string }) {
  const player = useVideoPlayer({ uri: source }, current => {
    current.loop = false;
    current.staysActiveInBackground = false;
    current.showNowPlayingNotification = false;
    current.play();
  });
  const [status, setStatus] = useState(player.status);

  useEffect(() => {
    setStatus(player.status);
    const subscription = player.addListener('statusChange', event => setStatus(event.status));
    return () => subscription.remove();
  }, [player]);

  return (
    <View style={{ width: '100%', height: '100%' }}>
      <VideoView
        player={player}
        nativeControls
        contentFit="contain"
        playsInline
        accessibilityLabel={title}
        style={{ width: '100%', height: '100%' }}
      />
      {status === 'error' ? (
        <Stack padding="md" gap="sm" alignItems="center">
          <Banner tone="warning">تعذّر تشغيل هذا الفيديو حاليًا. يمكنك إعادة المحاولة أو فتح الوجهة المرتبطة.</Banner>
          <Button compact variant="secondary" onPress={() => player.replace({ uri: source })}>إعادة المحاولة</Button>
        </Stack>
      ) : status === 'loading' ? (
        <Body role="status" color="muted">جارٍ تحميل الفيديو...</Body>
      ) : null}
    </View>
  );
}
