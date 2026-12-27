import { uuid } from 'expo';
import { File, Paths } from 'expo-file-system';
import type { OrderAudio } from '@bthwani/api-client';

export async function readVoice(uri: string): Promise<OrderAudio> {
  const file = new File(uri);
  try {
    if (!file.exists || file.size < 12 || file.size > 1048576) throw new Error('recording');
    return { mediaType: 'audio/mp4', base64: await file.base64() };
  } finally { if (file.exists) file.delete(); }
}
export async function voiceSource(audio: OrderAudio): Promise<{ uri: string; cleanup: () => void }> {
  const ext = audio.mediaType === 'audio/mp4' ? 'm4a' : audio.mediaType === 'audio/webm' ? 'webm' : 'ogg';
  const file = new File(Paths.cache, `bthwani-voice-${uuid.v4()}.${ext}`);
  file.create();
  try { await file.write(audio.base64, { encoding: 'base64' }); }
  catch (error) { if (file.exists) file.delete(); throw error; }
  return { uri: file.uri, cleanup: () => { if (file.exists) file.delete(); } };
}
export function discardVoice(uri: string) {
  const file = new File(uri);
  if (file.exists) file.delete();
}
