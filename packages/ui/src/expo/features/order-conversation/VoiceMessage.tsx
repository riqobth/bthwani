import Feather from '@expo/vector-icons/Feather';
import { useCallback, useEffect, useRef, useState } from 'react';
import { AppState, Pressable } from 'react-native';
import { requestRecordingPermissionsAsync, setAudioModeAsync, useAudioPlayer, useAudioPlayerStatus,
  useAudioRecorder, useAudioRecorderState } from 'expo-audio';
import type { OrderAudio } from '@bthwani/api-client';
import { radii } from '@bthwani/design-system';
import { Body, Button, Stack } from '../../components/primitives';
import { useDesignTheme } from '../../theme/provider';
import { discardVoice, readVoice, voiceSource } from './voice-file';
import { voiceRecordingOptions } from './recording-options';

export function VoicePlayback({ audio }: { audio: OrderAudio }) {
  const player = useAudioPlayer(null);
  const status = useAudioPlayerStatus(player);
  const [ready, setReady] = useState(false);
  const [error, setError] = useState(false);
  useEffect(() => {
    let live = true;
    let cleanup: (() => void) | undefined;
    void voiceSource(audio).then(source => {
      if (!live) { source.cleanup(); return; }
      cleanup = source.cleanup;
      player.replace(source.uri);
      setReady(true);
    }).catch(() => { if (live) setError(true); });
    return () => { live = false; player.pause(); cleanup?.(); };
  }, [audio, player]);
  return <Stack gap="xs">
    <Button disabled={!ready} onPress={() => {
      if (status.playing) player.pause();
      else { void player.seekTo(0).then(() => player.play()).catch(() => setError(true)); }
    }}>{status.playing ? 'إيقاف التشغيل' : 'تشغيل الرسالة الصوتية'}</Button>
    {error ? <Body role="alert">تعذّر تشغيل التسجيل.</Body> : null}
  </Stack>;
}

let recordingOwner: symbol | undefined;

export function VoiceRecorder({ disabled, onReady, onBusy, compact = false }: {
  disabled: boolean; onReady: (audio: OrderAudio) => void; onBusy: (busy: boolean) => void; compact?: boolean;
}) {
  const theme = useDesignTheme();
  const recorder = useAudioRecorder(voiceRecordingOptions());
  const state = useAudioRecorderState(recorder, 250);
  const [phase, setPhase] = useState<'idle' | 'recording' | 'working'>('idle');
  const [error, setError] = useState('');
  const owner = useRef(Symbol('voice'));
  const active = useRef(false);
  const live = useRef(true);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const stopping = useRef(false);
  const onReadyRef = useRef(onReady);
  onReadyRef.current = onReady;
  const onBusyRef = useRef(onBusy);
  onBusyRef.current = onBusy;
  const release = useCallback(async () => {
    if (recordingOwner !== owner.current) return;
    try { await setAudioModeAsync({ allowsRecording: false }); }
    finally { if (recordingOwner === owner.current) recordingOwner = undefined; }
  }, []);
  const stop = useCallback(async (keep: boolean) => {
    if (!active.current || stopping.current) return;
    stopping.current = true;
    if (timer.current !== undefined) clearTimeout(timer.current);
    if (live.current) setPhase('working');
    try {
      await recorder.stop();
      const uri = recorder.uri;
      if (!uri) throw new Error('recording');
      if (keep && live.current) {
        const audio = await readVoice(uri);
        if (live.current) onReadyRef.current(audio);
      } else discardVoice(uri);
    } catch {
      if (live.current) setError('تعذّر حفظ التسجيل. تحقق من إذن الميكروفون وحجم الملف.');
    } finally {
      active.current = false; stopping.current = false;
      await release().catch(() => {});
      if (live.current) { setPhase('idle'); onBusyRef.current(false); }
    }
  }, [recorder, release]);
  useEffect(() => {
    live.current = true;
    const subscription = AppState.addEventListener('change', next => {
      if (next === 'background' && active.current) void stop(false);
    });
    return () => {
      subscription.remove();
      live.current = false;
      onBusyRef.current(false);
      if (timer.current !== undefined) clearTimeout(timer.current);
      if (active.current && !stopping.current) {
        stopping.current = true;
        void recorder.stop().then(() => { if (recorder.uri) discardVoice(recorder.uri); }).catch(() => {}).finally(() => { void release().catch(() => {}); });
      }
    };
  }, [recorder, release, stop]);
  async function start() {
    if (disabled || phase !== 'idle') return;
    if (recordingOwner) { setError('يوجد تسجيل صوتي جارٍ في محادثة أخرى.'); return; }
    recordingOwner = owner.current;
    onBusy(true); setPhase('working'); setError('');
    try {
      const permission = await requestRecordingPermissionsAsync();
      if (!live.current) { await release(); return; }
      if (!permission.granted) { await release(); setError('لم يُسمح باستخدام الميكروفون.'); setPhase('idle'); onBusy(false); return; }
      await setAudioModeAsync({ allowsRecording: true, playsInSilentMode: true });
      await recorder.prepareToRecordAsync();
      if (!live.current) { await release(); return; }
      recorder.record();
      active.current = true; setPhase('recording');
      timer.current = setTimeout(() => void stop(true), 30000);
    } catch {
      await release().catch(() => {});
      if (live.current) { setError('تعذّر بدء التسجيل.'); setPhase('idle'); onBusy(false); }
    }
  }
  return <Stack gap="xs">
    {phase === 'recording' ? <>
      <Body size="caption" role="status">جارٍ التسجيل · {Math.floor(state.durationMillis / 1000)} ث</Body>
      <Button compact onPress={() => void stop(true)}>إنهاء التسجيل</Button>
      <Button compact variant="ghost" onPress={() => void stop(false)}>إلغاء</Button>
    </> : compact ? <Pressable accessibilityRole="button" accessibilityLabel="تسجيل رسالة صوتية حتى 30 ثانية"
      disabled={disabled || phase === 'working'} onPress={() => void start()}
      style={{width:40,height:40,alignItems:'center',justifyContent:'center',borderRadius:radii.pill,
       backgroundColor:theme.tint,borderWidth:1,borderColor:theme.border,opacity:disabled||phase==='working'?0.5:1}}>
      <Feather name="mic" size={18} color={theme.accent} accessible={false}/>
    </Pressable> : <Button disabled={disabled || phase === 'working'} variant="secondary"
      onPress={() => void start()}>تسجيل رسالة صوتية حتى 30 ثانية</Button>}
    {error ? <Body size="caption" role="alert" color="warning">{error}</Body> : null}
  </Stack>;
}
