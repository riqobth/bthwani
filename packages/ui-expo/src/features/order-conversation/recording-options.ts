import { RecordingPresets } from 'expo-audio';

// Browser codecs vary. The recorder's actual blob type is checked before sending.
export function voiceRecordingOptions() {
  const types = ['audio/webm', 'audio/mp4', 'audio/ogg'];
  const mimeType = typeof MediaRecorder !== 'undefined'
    ? types.find(type => MediaRecorder.isTypeSupported(type))
    : undefined;
  return { ...RecordingPresets.HIGH_QUALITY,
    web: { ...RecordingPresets.HIGH_QUALITY.web, ...(mimeType ? { mimeType } : {}) } };
}
