import * as DocumentPicker from "expo-document-picker";
import { File } from "expo-file-system";
import { Platform } from "react-native";
import type { StoreMediaKind } from "@bthwani/api-client";

function readWebFile(file: globalThis.File): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onerror = () => reject(Error("تعذر قراءة الصورة."));
    reader.onload = () =>
      typeof reader.result === "string" && reader.result.includes(",")
        ? resolve(reader.result.slice(reader.result.indexOf(",") + 1))
        : reject(Error("تعذر قراءة الصورة."));
    reader.readAsDataURL(file);
  });
}
export async function readStoreMediaFile(
  kind: StoreMediaKind,
): Promise<string | null> {
  const types = kind === "logo" ? ["image/png"] : ["image/png", "image/jpeg"];
  const result = await DocumentPicker.getDocumentAsync({
    type: types,
    copyToCacheDirectory: true,
    base64: false,
  });
  if (result.canceled) return null;
  const asset = result.assets[0],
    limit = kind === "logo" ? 512 * 1024 : 2 * 1024 * 1024;
  if (!asset || (asset.size !== undefined && asset.size > limit))
    throw Error("الصورة أكبر من الحد المسموح.");
  if (Platform.OS === "web") {
    if (
      !asset.file ||
      asset.file.size > limit ||
      !types.includes(asset.file.type)
    )
      throw Error("صيغة الصورة غير مدعومة.");
    return readWebFile(asset.file);
  }
  const file = new File(asset.uri);
  if (file.size > limit) throw Error("الصورة أكبر من الحد المسموح.");
  return file.base64();
}
