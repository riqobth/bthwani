import { useState } from "react";
import { router, useLocalSearchParams } from "expo-router";
import type {
  ActiveServiceArea,
  CustomerAddress,
  Order,
  ReviewedCheckout,
  Session,
  WalletBalance,
} from "@bthwani/api-client";
import { ServiceError } from "@bthwani/api-client";
import { Body, ItemTitle, Stack } from "@bthwani/ui-expo/components";
import { partialBoardRead, type Client, DeliveryBoard } from "@bthwani/ui-expo/delivery-board";
import { AddressesPanel } from "../addresses/AddressesPanel";
import { Market } from "../discovery/Market";
import { useCartDraftBook } from "../discovery/useCartDraftBook";

import { CustomerOrders, type OrderFilter } from "../orders/CustomerOrders";
import { CustomerOrderReceipt } from "../orders/CustomerOrderReceipt";

type Account = {
  orders: Order[];
  wallet: WalletBalance[];
  attempts: ReviewedCheckout[];
  journey: Awaited<ReturnType<Client["checkoutJourney"]>>;
  journeyHistory: Awaited<ReturnType<Client["checkoutJourneyHistory"]>>;
  addresses: CustomerAddress[];
  addressesReady: boolean;
  serviceAreas: ActiveServiceArea[];
  serviceAreasReady: boolean;
  unavailable: string[];
};
async function loadCustomer(
  client: Client,
  session: Session,
): Promise<Account[] | import("@bthwani/ui-expo/delivery-board").PartialBoardRead<Account>> {
  const [orders, wallet, attempts, journey, journeyHistory, addresses, serviceAreas] = await Promise.allSettled([
    client.customerOrders(session),
    client.wallet(session),
    client.listCheckoutAttempts(session),
    client.checkoutJourney(session),
    client.checkoutJourneyHistory(session),
    client.customerAddresses(session),
    client.listActiveServiceAreas(),
  ]);
  const unavailable = [
    orders.status === "rejected" ? "الطلبات" : null,
    wallet.status === "rejected" ? "المحفظة" : null,
    attempts.status === "rejected" ? "محاولات الشراء" : null,
    journey.status === "rejected" ? "استعادة مراجعة السلال" : null,
    journeyHistory.status === "rejected" ? "سجل مراجعات السلال" : null,
  ].filter((value): value is string => value !== null);
  const rejected = [orders, wallet, attempts, journey, journeyHistory, addresses].filter(result=>result.status==='rejected');
  const fatal = rejected.find(result=>{
    const error=result.reason;
    return error instanceof ServiceError?![502,503,504].includes(error.status):!(error instanceof TypeError);
  });
  if(fatal)throw fatal.reason;
  const data = [
    {
      orders: orders.status === "fulfilled" ? orders.value : [],
      wallet: wallet.status === "fulfilled" ? wallet.value : [],
      attempts: attempts.status === "fulfilled" ? attempts.value : [],
      journey: journey.status === "fulfilled" ? journey.value : null,
      journeyHistory: journeyHistory.status === "fulfilled" ? journeyHistory.value : [],
      addresses: addresses.status === "fulfilled" ? addresses.value : [],
      addressesReady: addresses.status === "fulfilled",
      serviceAreas: serviceAreas.status === "fulfilled" ? serviceAreas.value : [],
      serviceAreasReady: serviceAreas.status === "fulfilled",
      unavailable,
    },
  ];
  const [firstFailure] = rejected;
  return firstFailure?partialBoardRead(data,firstFailure.reason):data;
}
export default function Customer() {
  const draftBook = useCartDraftBook();
  const [orderFilter, setOrderFilter] = useState<OrderFilter>("all");
  const { order } = useLocalSearchParams<{order?:string}>();
  const onLogout=()=>{draftBook.forget();setOrderFilter("all");};
  if(order!==undefined)return <CustomerOrderReceipt key={String(order)} rawID={order} onLogout={onLogout}/>;

  return (
    <DeliveryBoard<Account>
      enrollmentRole="customer"
      title="المتاجر"
      subtitle="اختر منتجاتك وتابع طلبك حتى الاستلام."
      empty="لا توجد طلبات بعد."
      market={(api, scope, busy, commit, rows, draftOwner, canEditDraft) => (
        <Market
          pending={scope ? (rows?.[0]?.attempts ?? []) : []}
          journey={scope ? (rows?.[0]?.journey ?? null) : null}
          journeyHistory={scope ? (rows?.[0]?.journeyHistory ?? []) : []}
          api={api}
          scope={scope}
          busy={busy}
          commit={commit}
          owner={draftOwner}
          canEditDraft={canEditDraft}
          canCheckout={!rows?.[0]?.unavailable.includes("محاولات الشراء")}
          draftBook={draftBook}
          savedAddresses={scope ? (rows?.[0]?.addresses ?? []) : []}
        />
      )}
      load={loadCustomer}
      onLogout={onLogout}
      render={(rows, send, busy, commit) =>
        rows.map(({ orders, wallet, addresses, addressesReady, serviceAreas, serviceAreasReady, unavailable }) => {
          return (
            <Stack key="account" gap="md">
              <AddressesPanel
                addresses={addresses}
                addressesReady={addressesReady}
                serviceAreas={serviceAreas}
                serviceAreasReady={serviceAreasReady}
                busy={busy}
                commit={commit}
              />
              <ItemTitle align="right">طلباتي</ItemTitle>
              {unavailable.length ? (
                <Stack
                  gap="xs"
                  background="warningSurface"
                  padding="md"
                  radius="card"
                >
                  <Body align="right" role="status">
                    تعذرت قراءة {unavailable.join("، ")}. البيانات المتاحة أدناه
                    ما زالت معروضة. استخدم تحديث الآن لإعادة القراءة.
                  </Body>
                </Stack>
              ) : null}
              {wallet.map((w) => (
                <Body key={w.accountId} align="right">
                  الرصيد المتاح {w.balanceMinor} {w.currency}
                </Body>
              ))}
              {!unavailable.includes("الطلبات") ? (
                <CustomerOrders orders={orders} filter={orderFilter} onFilter={setOrderFilter} onReceipt={id=>router.replace({pathname:"/",params:{order:String(id)}})} send={send} busy={busy} commit={commit} />
              ) : null}
            </Stack>
          );
        })
      }
    />
  );
}
