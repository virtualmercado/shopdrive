/**
 * Browser storage that never throws. When the browser blocks or fills
 * localStorage/sessionStorage (SecurityError, QuotaExceededError), values are
 * kept in memory for the life of the page only. A value that cannot be read is
 * reported as absent, so callers must treat "absent" as "not granted".
 *
 * What this page last wrote or removed always wins over an older copy the
 * browser still holds: a failed write or removal is remembered in memory (a
 * removal as `null`) and read back before the browser's copy.
 */
export type StorageKind = "local" | "session";

const memory: Record<StorageKind, Map<string, string | null>> = {
  local: new Map(),
  session: new Map(),
};

const backing = (kind: StorageKind): Storage | null => {
  try {
    if (typeof window === "undefined") return null;
    return kind === "local" ? window.localStorage : window.sessionStorage;
  } catch {
    return null;
  }
};

export const safeStorageGet = (kind: StorageKind, key: string): string | null => {
  if (memory[kind].has(key)) return memory[kind].get(key) ?? null;
  try {
    return backing(kind)?.getItem(key) ?? null;
  } catch {
    return null;
  }
};

/** Returns true when the value reached real browser storage, false when it is kept in memory only. */
export const safeStorageSet = (kind: StorageKind, key: string, value: string): boolean => {
  try {
    const storage = backing(kind);
    if (storage) {
      try {
        storage.setItem(key, value);
      } catch {
        // Full storage: drop the older copy of this key so it cannot come back, then retry once.
        storage.removeItem(key);
        storage.setItem(key, value);
      }
      memory[kind].delete(key);
      notifyHealth();
      return true;
    }
  } catch {
    /* fall through to memory */
  }
  memory[kind].set(key, value);
  notifyHealth();
  return false;
};

export const safeStorageRemove = (kind: StorageKind, key: string): void => {
  let removed = false;
  try {
    const storage = backing(kind);
    if (storage) {
      storage.removeItem(key);
      removed = true;
    }
  } catch {
    /* remembered as removed below */
  }
  if (removed) memory[kind].delete(key);
  else memory[kind].set(key, null);
  notifyHealth();
};

// ---- Storage health: lets a screen warn the visitor that nothing is being kept. ----

const PROBE_KEY = "__shopdrive_storage_check__";
const probeResult: Partial<Record<StorageKind, boolean>> = {};

const probe = (kind: StorageKind): boolean => {
  if (probeResult[kind] === undefined) {
    try {
      const storage = backing(kind);
      if (!storage) throw new Error("unavailable");
      storage.setItem(PROBE_KEY, "1");
      storage.removeItem(PROBE_KEY);
      probeResult[kind] = true;
    } catch {
      probeResult[kind] = false;
    }
  }
  return probeResult[kind] as boolean;
};

/** False when the browser refuses writes, or when something this page saved is held in memory only. */
export const isStoragePersisting = (kind: StorageKind): boolean => probe(kind) && memory[kind].size === 0;

export type StorageHealth = "ok" | "local" | "session" | "both";

export const getStorageHealth = (): StorageHealth => {
  const local = isStoragePersisting("local");
  const session = isStoragePersisting("session");
  if (local && session) return "ok";
  if (!local && !session) return "both";
  return local ? "session" : "local";
};

const healthListeners = new Set<() => void>();
const notifyHealth = () => healthListeners.forEach((listener) => listener());

export const subscribeStorageHealth = (listener: () => void): (() => void) => {
  healthListeners.add(listener);
  return () => healthListeners.delete(listener);
};

/** Test-only: forget values kept in memory. */
export const resetSafeStorageMemory = (): void => {
  memory.local.clear();
  memory.session.clear();
  delete probeResult.local;
  delete probeResult.session;
};
