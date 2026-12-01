import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetSafeStorageMemory, safeStorageGet, safeStorageRemove, safeStorageSet } from "./safeStorage";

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
});
