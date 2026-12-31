import { useState } from "react";
import type { productClient, Session, Store } from "@bthwani/api-client";
import { layout } from "@bthwani/design-system";
import { Body, Button, Row, SectionTitle, Stack } from "@bthwani/ui/components";
import { StorePreparationEstimatePanel } from "../stores/preparation/StorePreparationEstimatePanel";
import { StaffCatalogWorkspace } from "./StaffCatalogWorkspace";
import { StaffOrdersWorkspace } from "./StaffOrdersWorkspace";
import { MerchantReservationsPanel } from "../reservations/MerchantReservationsPanel";
import { StoreEmployeesPanel } from "../employees/StoreEmployeesPanel";

export function StaffWorkspace({
  client,
  session,
  store,
  access,
  onRefresh,
  busy,
  reservationEligible = false,
  shoppingEnabled = true,
}: {
  client: ReturnType<typeof productClient>;
  session: Session;
  store: Store;
  access: "owner" | "manager" | "orders" | "catalog" | undefined;
  onRefresh: () => void;
  busy: boolean;
  reservationEligible?: boolean;
  shoppingEnabled?: boolean;
}) {
  const [section, setSection] = useState<"preparation" | "catalog" | "orders" | "reservations" | "employees">(
    access === "manager"
      ? !shoppingEnabled && reservationEligible
        ? "reservations"
        : "preparation"
      : access === "catalog"
        ? "catalog"
        : "orders",
  );
  const activeSection =
    !shoppingEnabled && reservationEligible && access === "manager"
      ? "reservations"
      : section;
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
          {shoppingEnabled ? (
            <>
              <Button
                selected={activeSection === "preparation"}
                variant={activeSection === "preparation" ? "tonal" : "secondary"}
                onPress={() => setSection("preparation")}
              >
                تقدير التجهيز
              </Button>
              <Button
                selected={activeSection === "orders"}
                variant={activeSection === "orders" ? "tonal" : "secondary"}
                onPress={() => setSection("orders")}
              >
                الطلبات
              </Button>
              <Button
                selected={activeSection === "catalog"}
                variant={activeSection === "catalog" ? "tonal" : "secondary"}
                onPress={() => setSection("catalog")}
              >
                المنتجات
              </Button>
            </>
          ) : null}
          {reservationEligible ? <Button
            selected={activeSection === "reservations"}
            variant={activeSection === "reservations" ? "tonal" : "secondary"}
            onPress={() => setSection("reservations")}
          >العروض والحجوزات</Button> : null}
          <Button
            selected={activeSection === "employees"}
            variant={activeSection === "employees" ? "tonal" : "secondary"}
            onPress={() => setSection("employees")}
          >سجل الموظفين</Button>
        </Row>
      ) : null}
      {activeSection === "preparation" && access === "manager" && shoppingEnabled ? (
        <StorePreparationEstimatePanel
          client={client}
          session={session}
          storeId={store.id}
        />
      ) : null}
      {activeSection === "catalog" &&
      shoppingEnabled &&
      (access === "manager" || access === "catalog") ? (
        <StaffCatalogWorkspace
          client={client}
          session={session}
          storeId={store.id}
          onDenied={onRefresh}
        />
      ) : null}
      {activeSection === "orders" && shoppingEnabled && (access === "manager" || access === "orders") ? (
        <StaffOrdersWorkspace
          client={client}
          session={session}
          storeId={store.id}
          onDenied={onRefresh}
        />
      ) : null}
      {activeSection === "reservations" && access === "manager" && reservationEligible ? (
        <MerchantReservationsPanel client={client} session={session} storeId={store.id} disabled={busy}/>
      ) : null}
      {activeSection === "employees" && access === "manager" ? (
        <StoreEmployeesPanel client={client} session={session} storeId={store.id} disabled={busy} />
      ) : null}
      <Button variant="secondary" disabled={busy} onPress={onRefresh}>
        تحديث صلاحيات المتاجر
      </Button>
    </Stack>
  );
}
