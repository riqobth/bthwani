import type {
  CatalogueProposal,
  SharedCatalogueVariant,
} from "@bthwani/api-client";
import { Badge, Body, Button, ItemTitle, Stack } from "@bthwani/ui-expo/components";

type Props = {
  rows: CatalogueProposal[];
  busy: boolean;
  blocked: boolean;
  onRefresh: () => void;
  onSelect: (variant: SharedCatalogueVariant) => void;
  onLoadMore: (lastId: number) => void;
};

export function CatalogueProposalList({
  rows,
  busy,
  blocked,
  onRefresh,
  onSelect,
  onLoadMore,
}: Props) {
  const lastRow = rows.at(-1);
  return (
    <>
      <ItemTitle>اقتراحات المتجر</ItemTitle>
      <Button variant="ghost" disabled={busy} onPress={onRefresh}>
        تحديث الاقتراحات
      </Button>
      {rows.map((r) => {
        const variant = r.variant;
        return (
          <Stack key={r.id} gap="xs">
            <Body>
              {r.title} · {r.label}
            </Body>
            <Badge
              tone={
                r.state === "approved"
                  ? "success"
                  : r.state === "rejected"
                    ? "warning"
                    : "neutral"
              }
            >
              {r.scope === "store" ? "خاص بمتجرك" : "مشترك"} ·{" "}
              {r.state === "pending"
                ? "قيد المراجعة"
                : r.state === "approved"
                  ? "معتمد"
                  : "مرفوض"}
            </Badge>
            {r.note ? <Body>{r.note}</Body> : null}
            {r.state === "approved" && variant ? (
              <Button disabled={blocked || busy} onPress={() => onSelect(variant)}>
                استخدام المنتج المعتمد
              </Button>
            ) : null}
          </Stack>
        );
      })}
      {rows.length >= 50 && lastRow ? (
        <Button disabled={busy} onPress={() => onLoadMore(lastRow.id)}>
          تحميل المزيد
        </Button>
      ) : null}
    </>
  );
}
