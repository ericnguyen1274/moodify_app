import { test } from "node:test";
import assert from "node:assert/strict";

// Giả lập Cache API của Cloudflare
const store = new Map();
globalThis.caches = {
  default: {
    async match(req) { const r = store.get(req.url); return r ? r.clone() : undefined; },
    async put(req, res) { store.set(req.url, res); },
  },
};

const { default: worker, normalizeVideos, parseDuration, validate } = await import("../src/index.js");

const ctx = { waitUntil: (p) => p };
const env = (extra = {}) => ({ YOUTUBE_API_KEY: "SECRET_KEY", ...extra });
const req = (path, headers = {}) => new Request(`https://proxy.test${path}`, { headers });

let calls = [];
function mockYouTube(handler) {
  calls = [];
  globalThis.fetch = async (url) => {
    calls.push(String(url));
    const { status, body } = handler(new URL(String(url)));
    return new Response(JSON.stringify(body), { status });
  };
}

const okHandler = (u) => {
  if (u.pathname.endsWith("/search")) return { status: 200, body: { items: [{ id: { videoId: "v1" } }, { id: { videoId: "v2" } }] } };
  return {
    status: 200,
    body: {
      items: [
        { id: "v1", snippet: { title: "Dua Lipa - Levitating (Official Audio)", channelTitle: "Dua Lipa" },
          contentDetails: { duration: "PT3M23S" }, status: { embeddable: true, privacyStatus: "public" } },
        { id: "v2", snippet: { title: "Levitating", channelTitle: "X" },
          contentDetails: { duration: "PT3M" }, status: { privacyStatus: "public" } },
      ],
    },
  };
};

test("parseDuration và validate", () => {
  assert.equal(parseDuration("PT1H2M3S"), 3723);
  assert.equal(parseDuration("PT45S"), 45);
  assert.equal(parseDuration("xyz"), null);
  assert.equal(validate(new URL("https://x/search?q=")).error, "invalid_query");
  assert.equal(validate(new URL("https://x/search?q=a&region=ZZZ")).error, "invalid_region");
  assert.equal(validate(new URL("https://x/search?q=a&max=99")).max, 10);
});

test("thiếu thông tin nhúng thì KHÔNG coi là nhúng được", () => {
  const items = normalizeVideos(["v2"], { items: [{ id: "v2", snippet: { title: "t", channelTitle: "c" }, status: {} }] });
  assert.equal(items[0].embeddable, false);
});

test("tìm kiếm trả về danh sách chuẩn hóa, không lộ khóa API, rồi cache", async () => {
  store.clear();
  mockYouTube(okHandler);
  const res = await worker.fetch(req("/search?q=Levitating%20Dua%20Lipa%20Official%20Audio&region=VN"), env(), ctx);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.items.length, 2);
  assert.equal(body.items[0].videoID, "v1");
  assert.equal(body.items[0].embeddable, true);
  assert.equal(body.items[0].durationSeconds, 203);
  assert.equal(body.items[1].embeddable, false);
  assert.ok(!JSON.stringify(body).includes("SECRET_KEY"));
  assert.equal(calls.length, 2);                       // search.list + videos.list
  assert.ok(calls[0].includes("videoEmbeddable=true"));

  // lần thứ hai: lấy từ cache, không gọi YouTube
  const again = await worker.fetch(req("/search?q=levitating%20dua%20lipa%20official%20audio&region=VN"), env(), ctx);
  assert.equal(again.status, 200);
  assert.equal(again.headers.get("x-moodify-cache"), "HIT");
  assert.equal(calls.length, 2);
});

test("hết hạn mức YouTube trả về 429 quotaExceeded", async () => {
  store.clear();
  mockYouTube(() => ({ status: 403, body: { error: { errors: [{ reason: "quotaExceeded" }] } } }));
  const res = await worker.fetch(req("/search?q=abc"), env(), ctx);
  assert.equal(res.status, 429);
  assert.equal((await res.json()).error, "quotaExceeded");
});

test("YouTube lỗi khác thì trả 502, phản hồi hỏng cũng không làm sập", async () => {
  store.clear();
  mockYouTube(() => ({ status: 500, body: {} }));
  assert.equal((await worker.fetch(req("/search?q=abc"), env(), ctx)).status, 502);
  store.clear();
  mockYouTube(() => ({ status: 200, body: { khong_co_items: true } }));
  assert.equal((await worker.fetch(req("/search?q=abc"), env(), ctx)).status, 502);
});

test("không có kết quả thì cache ngắn", async () => {
  store.clear();
  mockYouTube((u) => ({ status: 200, body: { items: [] } }));
  const res = await worker.fetch(req("/search?q=khong-co"), env(), ctx);
  assert.equal(res.status, 200);
  assert.deepEqual((await res.json()).items, []);
  assert.match(res.headers.get("cache-control"), /max-age=600/);
});

test("kiểm tra mã thông báo, phương thức và đường dẫn", async () => {
  store.clear();
  mockYouTube(okHandler);
  assert.equal((await worker.fetch(req("/search?q=a"), env({ APP_TOKEN: "t" }), ctx)).status, 401);
  assert.equal((await worker.fetch(req("/search?q=a", { "x-moodify-token": "t" }), env({ APP_TOKEN: "t" }), ctx)).status, 200);
  assert.equal((await worker.fetch(new Request("https://proxy.test/search?q=a", { method: "POST" }), env(), ctx)).status, 405);
  assert.equal((await worker.fetch(req("/khac"), env(), ctx)).status, 404);
  assert.equal((await worker.fetch(req("/health"), env(), ctx)).status, 200);
  assert.equal((await worker.fetch(req("/search?q="), env(), ctx)).status, 400);
});

test("giới hạn tốc độ và ngân sách ngày dùng KV", async () => {
  store.clear();
  mockYouTube(okHandler);
  const kv = new Map();
  const RATE = { async get(k) { return kv.get(k) ?? null; }, async put(k, v) { kv.set(k, v); } };
  const e = env({ RATE, RATE_PER_MINUTE: "2", DAILY_SEARCH_BUDGET: "1" });
  const h = { "cf-connecting-ip": "1.2.3.4" };
  assert.equal((await worker.fetch(req("/search?q=mot", h), e, ctx)).status, 200);      // dùng hết ngân sách ngày
  const second = await worker.fetch(req("/search?q=hai", h), e, ctx);                    // cache trượt, ngân sách đã hết
  assert.equal(second.status, 429);
  assert.equal((await second.json()).error, "quotaExceeded");
  const third = await worker.fetch(req("/search?q=ba", h), e, ctx);                      // vượt 2 lần/phút
  assert.equal(third.status, 429);
  assert.equal((await third.json()).error, "rate_limited");
});

test("máy chủ chưa cấu hình khóa API", async () => {
  store.clear();
  const res = await worker.fetch(req("/search?q=a"), {}, ctx);
  assert.equal(res.status, 500);
});
