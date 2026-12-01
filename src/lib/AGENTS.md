# src/lib
- Optional browser persistence (cookie notice, active store, cart) goes through `src/lib/safeStorage.ts` (never throws, page-memory fallback, absent = not granted); checkout attempts and auth storage keep their own fail-closed handling. Why: one unguarded storage read blanked the whole app when the browser blocked storage.
