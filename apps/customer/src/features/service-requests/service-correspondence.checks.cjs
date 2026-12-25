const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const Module = require("node:module");
const root = path.resolve(__dirname, "../../../../..");
const { confirmOperatorAccount } = require("../../../../operator/src/features/session/operator-scoped-access.ts");
const ts = Module.createRequire(path.join(root, "package.json"))('typescript-legacy');

class ServiceError extends Error {
  constructor(status) {
    super(String(status));
    this.status = status;
  }
}
function fixture(surface) {
  const customer = surface === "customer";
  const filename = path.join(
    root,
    customer
      ? "apps/customer/src/features/service-requests/ServiceCorrespondence.tsx"
      : "apps/operator/src/features/services/ServiceCorrespondence.tsx",
  );
  let hooks = [],
    cursor = 0,
    effects = [];
  const react = {
    useState(initial) {
      const i = cursor++;
      if (!(i in hooks))
        hooks[i] = typeof initial === "function" ? initial() : initial;
      return [
        hooks[i],
        (value) => {
          hooks[i] = typeof value === "function" ? value(hooks[i]) : value;
        },
      ];
    },
    useRef(initial) {
      const i = cursor++;
      if (!hooks[i]) hooks[i] = { current: initial };
      return hooks[i];
    },
    useEffect(effect, deps) {
      const i = cursor++,
        previous = hooks[i];
      if (!previous || deps.some((v, j) => !Object.is(v, previous.deps[j]))) {
        effects.push(() => {
          previous?.cleanup?.();
          hooks[i] = { deps, cleanup: effect() };
        });
      }
    },
  };
  const jsx = (type, props) => ({ type, props });
  const ui = Object.fromEntries(
    ["Badge", "Banner", "Body", "Button", "Field", "Row", "Stack"].map((k) => [
      k,
      k,
    ]),
  );
  const mocks = {
    react,
    "react/jsx-runtime": { jsx, jsxs: jsx, Fragment: "Fragment" },
    expo: { uuid: { v4: () => "12345678-1234-4234-8234-123456789012" } },
    "react-native": {
      AppState: {
        currentState: "active",
        addEventListener: () => ({ remove() {} }),
      },
    },
    "@bthwani/api-client": {
      ServiceError,
      validOrderMessageBody: (s) =>
        typeof s === "string" && s.length > 0 && !s.includes("\n"),
      parcelQuoteTimeLabel: () => "",
    },
    "@bthwani/ui-expo/components": ui,
    "@bthwani/ui-expo/date-time": { useProductDateTime: () => () => "" },
    "../session/useOperatorScopedAccess": {
      useOperatorScopedAccess: (client, session, onUnauthorized, onForbidden) => ({
        handle: (err) => {
          if (!(err instanceof ServiceError)) return false;
          if (err.status === 401) { onUnauthorized(); return true; }
          if (err.status !== 403) return false;
          void confirmOperatorAccount(
            () => client.me(session),
            (error) => error instanceof ServiceError && error.status === 401,
          ).then((outcome) => {
            if (outcome === "forbidden") onForbidden();
            if (outcome === "unauthorized") onUnauthorized();
          });
          return true;
        },
      }),
    },
    antd: {
      ...Object.fromEntries(
        ["Alert", "Button", "Space", "Tag", "Typography"].map((k) => [k, k]),
      ),
      Input: { TextArea: "TextArea" },
    },
  };
  const mod = new Module(filename, module);
  mod.filename = filename;
  mod.require = (id) => mocks[id] ?? require(id);
  mod._compile(
    ts.transpileModule(fs.readFileSync(filename, "utf8"), {
      compilerOptions: {
        module: ts.ModuleKind.CommonJS,
        target: ts.ScriptTarget.ES2022,
        jsx: ts.JsxEmit.ReactJSX,
      },
    }).outputText,
    filename,
  );
  return {
    render(props) {
      cursor = 0;
      effects = [];
      const outer = mod.exports.ServiceCorrespondence(props);
      const tree = outer.type(outer.props);
      const pending = effects;
      effects = [];
      for (const run of pending) run();
      return tree;
    },
    unmount() {
      for (const h of hooks) h?.cleanup?.();
      hooks = [];
    },
  };
}
function find(tree, type, label) {
  if (Array.isArray(tree)) {
    for (const child of tree) {
      const x = find(child, type, label);
      if (x) return x;
    }
    return;
  }
  if (!tree || typeof tree !== "object") return;
  if (
    tree.type === type &&
    (label === undefined || tree.props.children === label)
  )
    return tree.props;
  return find(tree.props?.children, type, label);
}
const settle = () => new Promise((resolve) => setImmediate(resolve));

for (const surface of ["customer", "operator"]) {
  test(`${surface} retries the same private command after a lost response and request switching`, async () => {
    const session = { mode: "browser" },
      calls = [],
      f = fixture(surface),
      other = fixture(surface);
    const list = async () => ({ items: [], more: false });
    const send = async (_session, id, intent) => {
      calls.push({ id, ...intent });
      if (calls.length === 1) throw new Error("response lost");
      return {
        id: 1,
        serviceRequestId: id,
        role: surface,
        body: intent.body,
        sentAt: "2026-12-24T00:00:00Z",
      };
    };
    const client = {
      me: async () => ({ personId: 7 }),
      context: () => "scope",
      listCustomerServiceCorrespondence: list,
      listOperatorServiceCorrespondence: list,
      sendCustomerServiceCorrespondence: send,
      sendOperatorServiceCorrespondence: send,
    };
    const props = {
      client,
      session,
      scope: "scope",
      person: 7,
      id: 19,
      status: "accepted",
      onUnauthorized() {},
      onForbidden() {},
      onChanged() {},
    };
    try {
      f.render(props);
      await settle();
      let tree = f.render(props);
      const field = find(tree, surface === "customer" ? "Field" : "TextArea");
      assert.ok(field);
      if (surface === "customer") field.onChangeText("رسالة خاصة");
      else field.onChange({ target: { value: "رسالة خاصة" } });
      tree = f.render(props);
      find(tree, "Button", "إرسال الرسالة").onPress?.();
      if (surface === "operator")
        find(tree, "Button", "إرسال الرسالة").onClick();
      await settle();
      tree = f.render(props);
      assert.ok(find(tree, "Button", "إعادة محاولة الرسالة نفسها"));
      f.unmount();
      other.render({ ...props, id: 20 });
      await settle();
      const otherTree = other.render({ ...props, id: 20 });
      const otherField = find(
        otherTree,
        surface === "customer" ? "Field" : "TextArea",
      );
      assert.equal(otherField.value, "");
      other.unmount();
      f.render(props);
      await settle();
      tree = f.render(props);
      const retry = find(tree, "Button", "إعادة محاولة الرسالة نفسها");
      assert.ok(retry);
      if (surface === "customer") retry.onPress();
      else retry.onClick();
      await settle();
      assert.deepEqual(calls, [calls[0], calls[0]]);
    } finally {
      f.unmount();
      other.unmount();
    }
  });
  test(`${surface} hides correspondence when account verification fails`, async () => {
    const f = fixture(surface);
    let reads = 0;
    const client = {
      me: async () => ({ personId: 99 }),
      context: () => "different",
      listCustomerServiceCorrespondence: async () => {
        reads++;
        return { items: [], more: false };
      },
      listOperatorServiceCorrespondence: async () => {
        reads++;
        return { items: [], more: false };
      },
    };
    const props = {
      client,
      session: { mode: "browser" },
      scope: "scope",
      person: 7,
      id: 19,
      status: "accepted",
      onUnauthorized() {},
      onForbidden() {},
      onChanged() {},
    };
    try {
      f.render(props);
      await settle();
      const tree = f.render(props);
      assert.equal(reads, 0);
      assert.equal(
        find(tree, surface === "customer" ? "Field" : "TextArea"),
        undefined,
      );
    } finally {
      f.unmount();
    }
  });
  test(`${surface} keeps closed history readable without offering a new send`, async () => {
    const f = fixture(surface);
    const client = {
      me: async () => ({ personId: 7 }),
      context: () => "scope",
      listCustomerServiceCorrespondence: async () => ({
        items: [],
        more: false,
      }),
      listOperatorServiceCorrespondence: async () => ({
        items: [],
        more: false,
      }),
    };
    const props = {
      client,
      session: { mode: "browser" },
      scope: "scope",
      person: 7,
      id: 19,
      status: "completed",
      onUnauthorized() {},
      onForbidden() {},
      onChanged() {},
    };
    try {
      f.render(props);
      await settle();
      const tree = f.render(props);
      assert.equal(
        find(tree, surface === "customer" ? "Field" : "TextArea"),
        undefined,
      );
      assert.ok(find(tree, "Button", "تحديث المراسلات"));
    } finally {
      f.unmount();
    }
  });
  test(`${surface} preserves the draft after a conflict and refreshes the request`, async () => {
    const f = fixture(surface),
      session = { mode: "browser" };
    let changed = 0;
    const reject = async () => {
      throw new ServiceError(409);
    };
    const list = async () => ({ items: [], more: false });
    const client = {
      me: async () => ({ personId: 7 }),
      context: () => "scope",
      listCustomerServiceCorrespondence: list,
      listOperatorServiceCorrespondence: list,
      sendCustomerServiceCorrespondence: reject,
      sendOperatorServiceCorrespondence: reject,
    };
    const props = {
      client,
      session,
      scope: "scope",
      person: 7,
      id: 19,
      status: "accepted",
      onUnauthorized() {},
      onForbidden() {},
      onChanged() {
        changed++;
      },
    };
    try {
      f.render(props);
      await settle();
      let tree = f.render(props),
        field = find(tree, surface === "customer" ? "Field" : "TextArea");
      if (surface === "customer") field.onChangeText("مسودة خاصة");
      else field.onChange({ target: { value: "مسودة خاصة" } });
      tree = f.render(props);
      const send = find(tree, "Button", "إرسال الرسالة");
      if (surface === "customer") send.onPress();
      else send.onClick();
      await settle();
      assert.equal(changed, 1);
      f.unmount();
      f.render(props);
      await settle();
      tree = f.render(props);
      field = find(tree, surface === "customer" ? "Field" : "TextArea");
      assert.equal(field.value, "مسودة خاصة");
    } finally {
      f.unmount();
    }
  });
}

for (const surface of ["customer", "operator"]) {
  test(`${surface} distinguishes concealed access from an unavailable service`, async () => {
    for (const status of [404, 503]) {
      const f = fixture(surface);
      const fail = async () => {
        throw new ServiceError(status);
      };
      const client = {
        me: async () => ({ personId: 7 }),
        context: () => "scope",
        listCustomerServiceCorrespondence: fail,
        listOperatorServiceCorrespondence: fail,
      };
      const props = {
        client,
        session: { mode: "browser" },
        scope: "scope",
        person: 7,
        id: 19,
        status: "accepted",
        onUnauthorized() {},
        onForbidden() {},
        onChanged() {},
      };
      try {
        f.render(props);
        await settle();
        const tree = f.render(props),
          text = JSON.stringify(tree);
        assert.equal(
          find(tree, surface === "customer" ? "Field" : "TextArea"),
          undefined,
        );
        assert.equal(text.includes("لا يتوفر الوصول"), status === 404);
        assert.equal(
          text.includes("تعذّر التحقق من سجل المراسلات"),
          status === 503,
        );
      } finally {
        f.unmount();
      }
    }
  });
  test(`${surface} serializes slow polling reads`, async () => {
    const savedInterval = global.setInterval,
      savedClear = global.clearInterval;
    let tick,
      resolve,
      calls = 0;
    global.setInterval = (fn) => {
      tick = fn;
      return 1;
    };
    global.clearInterval = () => {};
    const f = fixture(surface);
    const list = () => {
      calls++;
      return new Promise((r) => {
        resolve = r;
      });
    };
    const client = {
      me: async () => ({ personId: 7 }),
      context: () => "scope",
      listCustomerServiceCorrespondence: list,
      listOperatorServiceCorrespondence: list,
    };
    const props = {
      client,
      session: { mode: "browser" },
      scope: "scope",
      person: 7,
      id: 19,
      status: "accepted",
      onUnauthorized() {},
      onForbidden() {},
      onChanged() {},
    };
    try {
      f.render(props);
      await settle();
      assert.equal(calls, 1);
      tick();
      tick();
      await settle();
      assert.equal(calls, 1);
      resolve({ items: [], more: false });
      await settle();
      assert.ok(
        find(f.render(props), surface === "customer" ? "Field" : "TextArea"),
      );
    } finally {
      f.unmount();
      global.setInterval = savedInterval;
      global.clearInterval = savedClear;
    }
  });
}

test("operator hides private messages while the tab is inactive and revalidates on return", async () => {
  const oldWindow = global.window,
    oldDocument = global.document;
  const events = new Map(),
    documentEvents = new Map();
  global.window = {
    addEventListener: (n, fn) => events.set(n, fn),
    removeEventListener: (n) => events.delete(n),
  };
  global.document = {
    visibilityState: "visible",
    addEventListener: (n, fn) => documentEvents.set(n, fn),
    removeEventListener: (n) => documentEvents.delete(n),
  };
  const f = fixture("operator");
  let denied = false,
    reads = 0;
  const client = {
    me: async () => {
      if (denied) throw new ServiceError(401);
      return { personId: 7 };
    },
    context: () => "scope",
    listOperatorServiceCorrespondence: async () => {
      reads++;
      return {
        items: [
          {
            id: 1,
            serviceRequestId: 19,
            role: "customer",
            body: "private text",
            sentAt: "2026-12-24T00:00:00Z",
          },
        ],
        more: false,
      };
    },
  };
  const props = {
    client,
    session: { mode: "browser" },
    scope: "scope",
    person: 7,
    id: 19,
    status: "accepted",
    onUnauthorized() {},
    onForbidden() {},
    onChanged() {},
  };
  try {
    f.render(props);
    await settle();
    assert.match(JSON.stringify(f.render(props)), /private text/);
    events.get("blur")();
    assert.doesNotMatch(JSON.stringify(f.render(props)), /private text/);
    denied = true;
    events.get("focus")();
    f.render(props);
    await settle();
    assert.doesNotMatch(JSON.stringify(f.render(props)), /private text/);
    assert.equal(reads, 1);
  } finally {
    f.unmount();
    if (oldWindow === undefined) delete global.window;
    else global.window = oldWindow;
    if (oldDocument === undefined) delete global.document;
    else global.document = oldDocument;
  }
});

test("operator isolates scoped 403 denial without ending an active Operator session", async () => {
  for (const isOperator of [true, false]) {
    const f = fixture("operator");
    let forbidden = 0;
    let unauthorized = 0;
    const client = {
      me: async () => ({ personId: 7, isOperator }),
      context: () => "scope",
      listOperatorServiceCorrespondence: async () => {
        throw new ServiceError(403);
      },
    };
    const props = {
      client,
      session: { mode: "browser" },
      scope: "scope",
      person: 7,
      id: 19,
      status: "accepted",
      onUnauthorized() { unauthorized += 1; },
      onForbidden() { forbidden += 1; },
      onChanged() {},
    };
    try {
      f.render(props);
      await settle();
      const text = JSON.stringify(f.render(props));
      assert.equal(unauthorized, 0);
      assert.equal(forbidden, isOperator ? 0 : 1);
      assert.match(text, /لا تتوفر صلاحية مراسلة هذا الطلب/);
    } finally {
      f.unmount();
    }
  }
});
