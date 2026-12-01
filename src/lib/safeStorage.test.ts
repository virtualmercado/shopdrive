import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { getStorageHealth, resetSafeStorageMemory, safeStorageGet, safeStorageRemove, safeStorageSet } from "./safeStorage";
import { cartStorageNotice, checkoutStorageNotice } from "./checkoutStorageNotice";

const security = (): never => { throw new DOMException("The operation is insecure.", "SecurityError"); };
const quota = (): never => { throw new DOMException("The quota has been exceeded.", "QuotaExceededError"); };

const fakeStorage = (overrides: Partial<Record<"getItem" | "setItem" | "removeItem", () => never>> = {}) => {
  const data = new Map<string, string>();
  return {
    data,
    getItem: overrides.getItem ?? ((k: string) => data.get(k) ?? null),
    setItem: overrides.setItem ?? ((k: string, v: string) => { data.set(k, v); }),
    removeItem: overrides.removeItem ?? ((k: string) => { data.delete(k); }),
  };
};

describe("safeStorage", () => {
  beforeEach(() => resetSafeStorageMemory());
  afterEach(() => vi.unstubAllGlobals());

  it("uses real storage when it is available", () => {
    const local = fakeStorage();
    vi.stubGlobal("window", { localStorage: local, sessionStorage: fakeStorage() });
    expect(safeStorageSet("local", "k", "v")).toBe(true);
    expect(local.data.get("k")).toBe("v");
    expect(safeStorageGet("local", "k")).toBe("v");
    expect(safeStorageGet("session", "k")).toBeNull();
    safeStorageRemove("local", "k");
    expect(local.data.has("k")).toBe(false);
    expect(safeStorageGet("local", "k")).toBeNull();
  });

  it("never throws and reports nothing stored when the browser blocks storage", () => {
    vi.stubGlobal("window", { get localStorage() { return security(); }, get sessionStorage() { return security(); } });
    expect(safeStorageGet("local", "vm_cookie_consent")).toBeNull();
    expect(safeStorageGet("session", "k")).toBeNull();
    expect(() => safeStorageRemove("local", "k")).not.toThrow();
  });

  it("keeps a value for the current page only when storage is blocked", () => {
    vi.stubGlobal("window", { get localStorage() { return security(); }, get sessionStorage() { return security(); } });
    expect(safeStorageSet("local", "k", "v")).toBe(false);
    expect(safeStorageGet("local", "k")).toBe("v");
    expect(safeStorageGet("session", "k")).toBeNull();
    resetSafeStorageMemory(); // a reload starts with empty memory
    expect(safeStorageGet("local", "k")).toBeNull();
  });

  it("survives storage whose methods throw on read, write and removal", () => {
    const broken = fakeStorage({ getItem: security, setItem: security, removeItem: security });
    vi.stubGlobal("window", { localStorage: broken, sessionStorage: broken });
    expect(safeStorageGet("local", "k")).toBeNull();
    expect(safeStorageSet("local", "k", "v")).toBe(false);
    expect(safeStorageGet("local", "k")).toBe("v");
    expect(() => safeStorageRemove("local", "k")).not.toThrow();
    expect(safeStorageGet("local", "k")).toBeNull();
  });

  it("keeps a value in memory when storage is full", () => {
    const full = fakeStorage({ setItem: quota });
    vi.stubGlobal("window", { localStorage: fakeStorage(), sessionStorage: full });
    expect(safeStorageSet("session", "k", "v")).toBe(false);
    expect(full.data.has("k")).toBe(false);
    expect(safeStorageGet("session", "k")).toBe("v");
    safeStorageRemove("session", "k");
    expect(safeStorageGet("session", "k")).toBeNull();
  });
  it("does not bring back an older saved copy after a newer write fails on full storage", () => {
    const full = fakeStorage({ setItem: quota });
    full.data.set("cart", "one item");
    vi.stubGlobal("window", { localStorage: full, sessionStorage: fakeStorage() });
    expect(safeStorageSet("local", "cart", "empty")).toBe(false);
    expect(full.data.has("cart")).toBe(false); // stale copy dropped, so a reload cannot restore it
    expect(safeStorageGet("local", "cart")).toBe("empty");
  });

  it("keeps a removal for the page when the browser will not delete the older copy", () => {
    const stuck = fakeStorage({ setItem: security, removeItem: security });
    stuck.data.set("cart", "one item");
    vi.stubGlobal("window", { localStorage: stuck, sessionStorage: fakeStorage() });
    expect(safeStorageSet("local", "cart", "empty")).toBe(false);
    expect(safeStorageGet("local", "cart")).toBe("empty");
    safeStorageRemove("local", "cart");
    expect(safeStorageGet("local", "cart")).toBeNull();
  });

  it("reports which storage is not keeping data, and the checkout guidance follows it", () => {
    vi.stubGlobal("window", { localStorage: fakeStorage(), sessionStorage: fakeStorage() });
    expect(getStorageHealth()).toBe("ok");
    expect(checkoutStorageNotice("ok")).toBeNull();

    resetSafeStorageMemory();
    vi.stubGlobal("window", { get localStorage() { return security(); }, sessionStorage: fakeStorage() });
    expect(getStorageHealth()).toBe("local");
    expect(checkoutStorageNotice("local")).toContain("será perdido se você recarregar");

    resetSafeStorageMemory();
    vi.stubGlobal("window", { localStorage: fakeStorage(), sessionStorage: fakeStorage({ setItem: quota }) });
    expect(getStorageHealth()).toBe("session");
    expect(checkoutStorageNotice("session")).toContain("finalização do pedido pode ficar indisponível");

    resetSafeStorageMemory();
    vi.stubGlobal("window", { get localStorage() { return security(); }, get sessionStorage() { return security(); } });
    expect(getStorageHealth()).toBe("both");
  });

  it("flags storage as not persisting once a real write falls back to memory", () => {
    let fail = false;
    const local = fakeStorage();
    const original = local.setItem as (k: string, v: string) => void;
    local.setItem = ((k: string, v: string) => { if (fail) quota(); original(k, v); }) as never;
    vi.stubGlobal("window", { localStorage: local, sessionStorage: fakeStorage() });
    expect(getStorageHealth()).toBe("ok");
    fail = true;
    safeStorageSet("local", "cart", "big");
    expect(getStorageHealth()).toBe("local");
  });
  it("warns in cart and checkout that changes may be lost and older items may return, only when storage fails", () => {
    expect(cartStorageNotice("ok")).toBeNull();
    expect(checkoutStorageNotice("ok")).toBeNull();
    expect(cartStorageNotice("session")).toBeNull(); // the cart itself is still being saved
    for (const health of ["local", "both"] as const) {
      for (const text of [cartStorageNotice(health), checkoutStorageNotice(health)]) {
        expect(text).toContain("Alterações feitas agora podem não ser preservadas");
        expect(text).toContain("itens salvos anteriormente podem reaparecer");
        expect(text).toContain("Confira os itens antes de finalizar a compra.");
      }
    }
    expect(checkoutStorageNotice("session")).toContain("Confira os itens antes de finalizar a compra.");
  });
});
