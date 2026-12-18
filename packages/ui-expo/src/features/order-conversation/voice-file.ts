import type { OrderAudio } from '@bthwani/api-client';

// Browser recordings are local blob URLs created by the recorder.
export async function readVoice(uri: string): Promise<OrderAudio> {
  if (!uri.startsWith('blob:')) throw new Error('recording');
  try {
    const blob = await (await fetch(uri)).blob();
    const mediaType = blob.type.split(';')[0];
    if (blob.size < 12 || blob.size > 1048576 ||
        (mediaType !== 'audio/webm' && mediaType !== 'audio/mp4' && mediaType !== 'audio/ogg')) throw new Error('recording');
    const base64 = await new Promise<string>((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => typeof reader.result === 'string' ? resolve(reader.result.split(',')[1] ?? '') : reject(new Error('recording'));
      reader.onerror = reject;
      reader.readAsDataURL(blob);
    });
    return { mediaType, base64 };
  } finally { URL.revokeObjectURL(uri); }
}

export async function voiceSource(audio: OrderAudio): Promise<{ uri: string; cleanup: () => void }> {
  return { uri: `data:${audio.mediaType};base64,${audio.base64}`, cleanup: () => {} };
}
export function discardVoice(uri: string) {
  if (uri.startsWith('blob:')) URL.revokeObjectURL(uri);
}
