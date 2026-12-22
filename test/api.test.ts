import { afterEach, describe, expect, test } from "bun:test";
import { MatterAPI, MatterAPIError } from "../src/api";

const ITEM = { object: "item", id: "itm_1", status: "archive" };
const RATE_LIMITED = { error: { code: "rate_limited", message: "Rate limit exceeded. Retry after 0 seconds." } };

let server: ReturnType<typeof Bun.serve> | undefined;

afterEach(() => {
  server?.stop(true);
  server = undefined;
});

/** Serve the given responses in order, repeating the last one, and count requests. */
function serve(responses: { status: number; retryAfter?: string }[]) {
  const state = { requests: 0 };
  server = Bun.serve({
    port: 0,
    fetch() {
      const r = responses[Math.min(state.requests, responses.length - 1)];
      state.requests++;
      const headers: Record<string, string> = { "Content-Type": "application/json" };
      if (r.retryAfter !== undefined) headers["Retry-After"] = r.retryAfter;
      return new Response(JSON.stringify(r.status === 429 ? RATE_LIMITED : ITEM), { status: r.status, headers });
    },
  });
  return state;
}

function client(waits: number[]) {
  return new MatterAPI("mat_test", `http://localhost:${server!.port}`, {
    onRateLimitRetry: (s) => waits.push(s),
  });
}

describe("rate limits", () => {
  test("waits out a 429 and returns the result", async () => {
    const state = serve([{ status: 429, retryAfter: "0" }, { status: 429, retryAfter: "0" }, { status: 200 }]);
    const waits: number[] = [];
    const item = await client(waits).updateItem("itm_1", { status: "archive" });
    expect(item.id).toBe("itm_1");
    expect(state.requests).toBe(3);
    expect(waits).toEqual([0, 0]);
  });

  test("gives up after three retries with the API's error", async () => {
    const state = serve([{ status: 429, retryAfter: "0" }]);
    const waits: number[] = [];
    const err = await client(waits).updateItem("itm_1", { status: "archive" }).catch((e) => e);
    expect(err).toBeInstanceOf(MatterAPIError);
    expect(err.status).toBe(429);
    expect(err.code).toBe("rate_limited");
    expect(err.message).toContain("Rate limit exceeded");
    expect(state.requests).toBe(4);
    expect(waits).toEqual([0, 0, 0]);
  });

  test("does not retry when asked to wait more than a minute", async () => {
    const state = serve([{ status: 429, retryAfter: "120" }]);
    const waits: number[] = [];
    const err = await client(waits).getItem("itm_1").catch((e) => e);
    expect(err.status).toBe(429);
    expect(state.requests).toBe(1);
    expect(waits).toEqual([]);
  });

  test("does not retry other errors", async () => {
    const state = serve([{ status: 500 }]);
    const err = await client([]).getItem("itm_1").catch((e) => e);
    expect(err.status).toBe(500);
    expect(state.requests).toBe(1);
  });
});
