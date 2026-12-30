import type { ClientContext } from "../../client-context";
import type { Session } from "./contracts";
import { ServiceError } from "../../service-error";
import { record } from "../../validation/primitives";

type VerificationFlow = {
  id: string;
  csrf?: string;
  state: "choose_method" | "sent_email" | "passed_challenge";
};
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function accountVerificationOperations(context: ClientContext) {
  const { mode, identityUrl, credentials, bounded, requireSession, headers } =
    context;
  function parse(value: unknown, expected?: string): VerificationFlow {
    if (
      !record(value) ||
      value.type !== (mode === "browser" ? "browser" : "api") ||
      typeof value.id !== "string" ||
      !uuid.test(value.id) ||
      (expected && value.id !== expected) ||
      !["choose_method", "sent_email", "passed_challenge"].includes(
        String(value.state),
      ) ||
      !record(value.ui) ||
      !Array.isArray(value.ui.nodes)
    )
      throw new ServiceError(503);
    let csrf: string | undefined;
    if (mode === "browser") {
      const nodes = value.ui.nodes.filter(
        (n: unknown) =>
          record(n) &&
          record(n.attributes) &&
          n.attributes.name === "csrf_token",
      );
      const node: unknown = nodes[0];
      if (
        nodes.length !== 1 ||
        !record(node) ||
        !record(node.attributes) ||
        typeof node.attributes.value !== "string" ||
        !node.attributes.value ||
        node.attributes.value.length > 1024
      )
        throw new ServiceError(503);
      csrf = node.attributes.value;
    }
    return {
      id: value.id,
      csrf,
      state: value.state as VerificationFlow["state"],
    };
  }
  async function request(
    session: Session,
    signal: AbortSignal,
    path: string,
    body?: Record<string, unknown>,
  ) {
    requireSession(session);
    try {
      return await fetch(identityUrl + path, {
        signal,
        credentials,
        redirect: "error",
        method: body ? "POST" : "GET",
        headers: {
          ...headers(session),
          Accept: "application/json",
          ...(body ? { "Content-Type": "application/json" } : {}),
        },
        ...(body ? { body: JSON.stringify(body) } : {}),
      });
    } catch {
      throw new ServiceError(503);
    }
  }
  return {
    verificationStart: (session: Session) =>
      bounded(async (signal) => {
        const r = await request(
          session,
          signal,
          "/self-service/verification/" +
            (mode === "browser" ? "browser" : "api"),
        );
        if (!r.ok) throw new ServiceError(r.status);
        return parse(await r.json());
      }),
    verificationSend: (
      session: Session,
      flow: VerificationFlow,
      email: string,
    ) =>
      bounded(async (signal) => {
        if (!uuid.test(flow.id) || !email || email.length > 320)
          throw new ServiceError(400);
        const r = await request(
          session,
          signal,
          "/self-service/verification?flow=" + encodeURIComponent(flow.id),
          {
            method: "code",
            email,
            ...(flow.csrf ? { csrf_token: flow.csrf } : {}),
          },
        );
        if (!r.ok) throw new ServiceError(r.status);
        const next = parse(await r.json(), flow.id);
        if (next.state !== "sent_email") throw new ServiceError(400);
        return next;
      }),
    verificationComplete: (
      session: Session,
      flow: VerificationFlow,
      code: string,
    ) =>
      bounded(async (signal) => {
        if (
          !uuid.test(flow.id) ||
          flow.state !== "sent_email" ||
          !/^\d{6,12}$/.test(code)
        )
          throw new ServiceError(400);
        const r = await request(
          session,
          signal,
          "/self-service/verification?flow=" + encodeURIComponent(flow.id),
          {
            method: "code",
            code,
            ...(flow.csrf ? { csrf_token: flow.csrf } : {}),
          },
        );
        if (!r.ok) throw new ServiceError(r.status);
        const next = parse(await r.json(), flow.id);
        if (next.state !== "passed_challenge") throw new ServiceError(400);
      }),
  };
}
