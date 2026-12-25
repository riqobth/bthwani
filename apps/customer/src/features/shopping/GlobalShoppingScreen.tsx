import { useCallback, useEffect, useState } from "react";
import { ScrollView } from "react-native";
import { Banner, Body, Button, Card, Field, SectionTitle, Stack } from "@bthwani/ui-expo/components";

type ShoppingRequest = {
  id: number;
  productUrl: string;
  optionsText: string;
  quantity: number;
  state: string;
  revision: number;
};

type Props = {
  baseUrl: string;
  authHeader?: string;
};

export function GlobalShoppingScreen({ baseUrl, authHeader }: Props) {
  const [items, setItems] = useState<ShoppingRequest[]>([]);
  const [productUrl, setProductUrl] = useState("");
  const [optionsText, setOptionsText] = useState("");
  const [quantity, setQuantity] = useState("1");
  const [message, setMessage] = useState("");
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    try {
      const res = await fetch(`${baseUrl}/shopping/requests`, {
        headers: authHeader ? { Authorization: authHeader } : {},
      });
      if (!res.ok) {
        setMessage("تعذر تحميل طلبات التسوق العالمي.");
        return;
      }
      const data = (await res.json()) as { items?: ShoppingRequest[] };
      setItems(data.items ?? []);
    } catch {
      setMessage("تعذر الاتصال بالخادم.");
    }
  }, [baseUrl, authHeader]);

  useEffect(() => {
    void load();
  }, [load]);

  async function submit() {
    const qty = Number.parseInt(quantity, 10);
    if (!productUrl.trim() || !Number.isFinite(qty) || qty < 1) {
      setMessage("أدخل رابط المنتج وكمية صحيحة.");
      return;
    }
    setBusy(true);
    setMessage("");
    try {
      const res = await fetch(`${baseUrl}/shopping/requests`, {
        method: "POST",
        headers: { "Content-Type": "application/json", ...(authHeader ? { Authorization: authHeader } : {}) },
        body: JSON.stringify({ productUrl: productUrl.trim(), optionsText: optionsText.trim(), quantity: qty }),
      });
      if (!res.ok) {
        setMessage("تعذر إنشاء الطلب. تحقق من الرابط والكمية.");
        return;
      }
      setProductUrl("");
      setOptionsText("");
      setQuantity("1");
      setMessage("تم إرسال طلب التسوق العالمي للمراجعة.");
      await load();
    } catch {
      setMessage("تعذر إرسال الطلب. أعد المحاولة.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <ScrollView>
      <Stack padding="lg" gap="md">
        <SectionTitle>التسوق العالمي المساعد</SectionTitle>
        {message ? <Banner tone="info">{message}</Banner> : null}
        <Card>
          <Stack gap="sm">
            <Field label="رابط المنتج" value={productUrl} onChangeText={setProductUrl} placeholder="https://..." autoCapitalize="none" />
            <Field label="الخيارات" value={optionsText} onChangeText={setOptionsText} placeholder="اللون أو المقاس" />
            <Field label="الكمية" value={quantity} onChangeText={setQuantity} keyboardType="number-pad" />
            <Button variant="primary" disabled={busy} onPress={() => void submit()}>
              {busy ? "جارٍ الإرسال..." : "إرسال الطلب"}
            </Button>
          </Stack>
        </Card>
        {items.map((item) => (
          <Card key={item.id}>
            <Body>{`طلب #${item.id} · ${item.state}`}</Body>
            <Body>{item.productUrl}</Body>
            <Body>{`الكمية: ${item.quantity}`}</Body>
          </Card>
        ))}
      </Stack>
    </ScrollView>
  );
}
