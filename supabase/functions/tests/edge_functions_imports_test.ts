// Boot/import guard for the Edge Functions.
//
// Every function must start without fetching a types-only package:
// the old `jsr:@supabase/functions-js/edge-runtime.d.ts` import made
// cold starts depend on the network for zero runtime benefit, and a
// failed fetch there takes the whole function down before its first
// line runs. Typing for the EdgeRuntime global now comes from the
// local ../_shared/edge_runtime.d.ts declaration instead.
//
// This test is a static scan on purpose: importing an index.ts would
// execute Deno.serve and start a server. It asserts the import graph
// stays free of functions-js and that each entry point still
// registers its handler.
//
// Run: deno test --allow-read supabase/functions/tests/

const functionsDir = new URL("../", import.meta.url);

async function entryPoints(): Promise<string[]> {
  const found: string[] = [];
  for await (const entry of Deno.readDir(functionsDir)) {
    if (!entry.isDirectory || entry.name.startsWith("_")) continue;
    if (entry.name === "tests") continue;
    const index = new URL(`${entry.name}/index.ts`, functionsDir);
    try {
      await Deno.stat(index);
      found.push(entry.name);
    } catch {
      // Directory without an entry point; not a deployable function.
    }
  }
  return found.sort();
}

Deno.test("no edge function imports jsr:@supabase/functions-js", async () => {
  const names = await entryPoints();
  if (names.length === 0) throw new Error("no edge functions found");
  for (const name of names) {
    const source = await Deno.readTextFile(
      new URL(`${name}/index.ts`, functionsDir),
    );
    if (source.includes("@supabase/functions-js")) {
      throw new Error(
        `${name}/index.ts still imports @supabase/functions-js; ` +
          "use the local _shared/edge_runtime.d.ts reference instead",
      );
    }
    if (!source.includes("Deno.serve")) {
      throw new Error(`${name}/index.ts does not register Deno.serve`);
    }
  }
});

Deno.test("shared edge runtime types stay local", async () => {
  const types = await Deno.readTextFile(
    new URL("_shared/edge_runtime.d.ts", functionsDir),
  );
  if (!types.includes("declare namespace EdgeRuntime")) {
    throw new Error("_shared/edge_runtime.d.ts lost the EdgeRuntime types");
  }
});
