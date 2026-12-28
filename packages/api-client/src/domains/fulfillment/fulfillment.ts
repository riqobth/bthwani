import type { ClientContext } from "../../client-context";
import type {DeliveryInput,SetStoreCaptainInput} from './contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import {
parseStoreCaptain,
parseStoreCaptains,
parseCaptainMissionHistory,
parseTasks,
proofPattern,
} from "./fulfillment-validation";
import { storeId } from "../../validation/primitives";
import { operatorPeakDispatchOperations } from "./peak-dispatch";
import { locationFreshnessOperations } from "./location-freshness";
import { captainShiftOperations } from "./captain-shifts";
import { captainJoinOperations } from "./captain-join";
import { dispatchRadiusOperations } from "./dispatch-radius";
export function fulfillmentOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    ...operatorPeakDispatchOperations(context),
    ...locationFreshnessOperations(context),
    ...captainShiftOperations(context),
    ...captainJoinOperations(context),
    ...dispatchRadiusOperations(context),
    captainMissionHistory:(s:Session,before?:number)=>bounded(async(signal)=>{
      if(before!==undefined&&!storeId(before))throw new ServiceError(400);
      const r=await api.GET('/captain/mission-history',{signal,headers:headers(s),params:{query:{before}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseCaptainMissionHistory(r.data,before);
    }),
    captainTasks: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/orders/deliveries", {
          signal,
          headers: writeHeaders(s),
          params: { query: { includeDeliverySource: true, includePickupLocation: true } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseTasks(r.data);
      }),
    delivery: (s: Session, id: number, body: DeliveryInput) =>
      bounded(async (signal) => {
        const hasVehicle =
          body.vehicleId !== undefined ||
          body.selectionRevision !== undefined ||
          body.identityRevision !== undefined;
        if (
          !storeId(id) ||
          !/^[1-9][0-9]{0,18}$/.test(body.revision) ||
          ![
            "claim",
            "decline",
            "pickup",
            "request",
            "withdraw",
            "receive",
          ].includes(body.action) ||
          (body.action === "receive"
            ? !proofPattern.test(body.handoffCode ?? "")
            : body.handoffCode !== undefined) ||
          (hasVehicle &&
            (body.action === "receive" ||
              !storeId(body.vehicleId) ||
              !storeId(body.selectionRevision) ||
              !storeId(body.identityRevision)))
        )
          throw new ServiceError(400);
        const r = await api.POST("/orders/{id}/delivery", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (r.data?.revision !== String(BigInt(body.revision) + BigInt(1)))
          throw new ServiceError(503);
        return r.data.revision;
      }),
    storeCaptains: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/captains", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseStoreCaptains(r.data);
      }),
    setStoreCaptain: (
      s: Session,
      id: number,
      personId: number,
      body: SetStoreCaptainInput,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(personId) ||
          typeof body.active !== "boolean"
        )
          throw new ServiceError(400);
        const r = await api.PUT("/stores/{id}/captains/{personId}", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, personId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseStoreCaptain(r.data);
        if (saved.personId !== personId || saved.active !== body.active)
          throw new ServiceError(503);
        return saved;
      }),
  };
}
