import { useState } from "react";
import type { productClient, Session, Store } from "@bthwani/api-client";
import { layout } from "@bthwani/design-system";
import { Body, Button, Row, SectionTitle, Stack } from "@bthwani/ui/components";
import { StorePreparationEstimatePanel } from "../stores/preparation/StorePreparationEstimatePanel";
import { StaffCatalogWorkspace } from "./StaffCatalogWorkspace";
import { StaffOrdersWorkspace } from "./StaffOrdersWorkspace";
import { MerchantReservationsPanel } from "../reservations/MerchantReservationsPanel";

export function StaffWorkspace({
  client,
  session,
  store,
  access,
  onRefresh,
  busy,
  reservationEligible = false,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
  store: Store;
  access: "owner" | "manager" | "orders" | "catalog" | undefined;
  onRefresh: () => void;
  busy: boolean;
  reservationEligible?: boolean;
}) {
  const [section, setSection] = useState<"preparation" | "catalog" | "orders" | "reservations">(
    access === "manager"
      ? "preparation"
      : access === "catalog"
        ? "catalog"
        : "orders",
  );
  return (
    <Stack
      gap="lg"
      width="100%"
      maxWidth={layout.workspace.maxContent}
      alignSelf="center"
      testID="merchant-staff-workspace"
    >
      <SectionTitle>{store.name}</SectionTitle>
      <Body color="muted">
        {access === "manager"
          ? "مساحة مدير المتجر"
          : access === "orders"
            ? "صلاحية الطلبات"
            : "صلاحية المنتجات"}
      </Body>
      {access === "manager" ? (
        <Row gap="sm" flexWrap="wrap">
          <Button
            selected={section === "preparation"}
            variant={section === "preparation" ? "tonal" : "secondary"}
            onPress={() => setSection("preparation")}
          >
            تقدير التجهيز
          </Button>
          <Button
            selected={section === "orders"}
            variant={section === "orders" ? "tonal" : "secondary"}
            onPress={() => setSection("orders")}
          >
            الطلبات
          </Button>
          <Button
            selected={section === "catalog"}
            variant={section === "catalog" ? "tonal" : "secondary"}
            onPress={() => setSection("catalog")}
          >
            المنتجات
          </Button>
          {reservationEligible ? <Button
            selected={section === "reservations"}
            variant={section === "reservations" ? "tonal" : "secondary"}
            onPress={() => setSection("reservations")}
          >العروض والحجوزات</Button> : null}
        </Row>
      ) : null}
      {section === "preparation" && access === "manager" ? (
        <StorePreparationEstimatePanel
          client={client}
          session={session}
          storeId={store.id}
        />
      ) : null}
      {section === "catalog" &&
      (access === "manager" || access === "catalog") ? (
        <StaffCatalogWorkspace
          client={client}
          session={session}
          storeId={store.id}
          onDenied={onRefresh}
        />
      ) : null}
      {section === "orders" && (access === "manager" || access === "orders") ? (
        <StaffOrdersWorkspace
          client={client}
          session={session}
          storeId={store.id}
          onDenied={onRefresh}
        />
      ) : null}
      {section === "reservations" && access === "manager" && reservationEligible ? (
        <MerchantReservationsPanel client={client} session={session} storeId={store.id} disabled={busy}/>
      ) : null}
      <Button variant="secondary" disabled={busy} onPress={onRefresh}>
        تحديث صلاحيات المتاجر
      </Button>
    </Stack>
  );
}
