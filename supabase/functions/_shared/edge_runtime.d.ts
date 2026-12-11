// Local replacement for the types-only
// `jsr:@supabase/functions-js/edge-runtime.d.ts` import.
//
// That import fetched a package over the network on every cold start
// just to declare the EdgeRuntime global for the type checker; it has
// no runtime effect. This declaration file gives editors and
// `deno check` the same typing with no network fetch, and the
// triple-slash reference that points here is erased at runtime.
//
// Only the surface Kenza functions may use is declared. Add to it
// here instead of re-adding a remote types import.
declare namespace EdgeRuntime {
  /** Keep the worker alive until [promise] settles (background work). */
  function waitUntil(promise: Promise<unknown>): void;
}
