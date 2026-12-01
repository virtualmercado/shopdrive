/**
 * Browser storage that never throws. When the browser blocks or fills
 * localStorage/sessionStorage (SecurityError, QuotaExceededError), values are
 * kept in memory for the life of the page only. A value that cannot be read is
 * reported as absent, so callers must treat "absent" as "not granted".
 */
export type StorageKind = "local" | "session";

const memory: Record<StorageKind, Map<string, string>> = {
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
  try {
    const value = backing(kind)?.getItem(key);
    if (value !== null && value !== undefined) return value;
  } catch {
    /* fall through to memory */
  }
  return memory[kind].get(key) ?? null;
};

/** Returns true when the value reached real browser storage, false when it is kept in memory only. */
export const safeStorageSet = (kind: StorageKind, key: string, value: string): boolean => {
  try {
    const storage = backing(kind);
    if (storage) {
      storage.setItem(key, value);
      memory[kind].delete(key);
      return true;
    }
  } catch {
    /* fall through to memory */
  }
  memory[kind].set(key, value);
  return false;
};

export const safeStorageRemove = (kind: StorageKind, key: string): void => {
  memory[kind].delete(key);
  try {
    backing(kind)?.removeItem(key);
  } catch {
    /* nothing persisted to remove */
  }
};

/** Test-only: forget values kept in memory. */
export const resetSafeStorageMemory = (): void => {
  memory.local.clear();
  memory.session.clear();
};
