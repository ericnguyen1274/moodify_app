// Moodify YouTube proxy (Cloudflare Worker)
// - Giữ khóa YouTube Data API trên máy chủ (biến bí mật YOUTUBE_API_KEY), ứng dụng không bao giờ thấy khóa.
// - Cache kết quả 7 ngày bằng Cache API của Cloudflare, nên cùng một bài chỉ tốn hạn mức một lần cho mọi người dùng.
// - Giới hạn tốc độ theo IP (tùy chọn, cần KV RATE) và ngân sách tìm kiếm mỗi ngày (tùy chọn, cần KV RATE).
// - Chỉ chấp nhận GET /search?q=...&region=VN&max=6 và trả về danh sách video đã chuẩn hóa.
//
// Mỗi lần cache trượt tốn khoảng 101 đơn vị hạn mức (search.list = 100, videos.list = 1).

const YT = "https://www.googleapis.com/youtube/v3";
const CACHE_SECONDS = 7 * 24 * 3600;
const NEGATIVE_CACHE_SECONDS = 600;

export function json(body, status = 200, extra = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", ...extra },
  });
}

/** "PT1H2M3S" -> giây */
export function parseDuration(iso) {
  const m = /^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$/.exec(iso || "");
  if (!m) return null;
  return (+m[1] || 0) * 3600 + (+m[2] || 0) * 60 + (+m[3] || 0);
}

/** Chuẩn hóa phản hồi videos.list thành dạng mà ứng dụng đọc được. Thiếu thông tin nhúng = coi là KHÔNG nhúng được. */
export function normalizeVideos(ids, videosJson) {
  const byId = new Map((videosJson.items || []).map((v) => [v.id, v]));
  const items = [];
  for (const id of ids) {
    const v = byId.get(id);
    if (!v || !v.snippet) continue;
    const rr = (v.contentDetails || {}).regionRestriction || {};
    items.push({
      videoID: id,
      title: v.snippet.title || "",
      channelTitle: v.snippet.channelTitle || "",
      publishedAt: v.snippet.publishedAt || null,
      embeddable: !!(v.status && v.status.embeddable === true),
      isPublic: !v.status || v.status.privacyStatus === "public",
      durationSeconds: parseDuration((v.contentDetails || {}).duration),
      blockedRegions: rr.blocked || [],
      allowedRegions: rr.allowed || null,
    });
  }
  return items;
}

export function validate(url) {
  const q = (url.searchParams.get("q") || "").trim().replace(/\s+/g, " ");
  if (!q || q.length > 120) return { error: "invalid_query" };
  const region = (url.searchParams.get("region") || "VN").toUpperCase();
  if (!/^[A-Z]{2}$/.test(region)) return { error: "invalid_region" };
  const max = Math.min(10, Math.max(1, parseInt(url.searchParams.get("max") || "6", 10) || 6));
  return { q, region, max };
}

function isQuotaError(status, body) {
  if (status !== 403 && status !== 429) return false;
  const s = JSON.stringify(body || {});
  return /quotaExceeded|dailyLimitExceeded|rateLimitExceeded/.test(s);
}

async function rateLimit(env, request) {
  if (!env.RATE) return true;
  const ip = request.headers.get("cf-connecting-ip") || "unknown";
  const key = `rl:${ip}:${Math.floor(Date.now() / 60000)}`;
  const n = parseInt((await env.RATE.get(key)) || "0", 10);
  if (n >= parseInt(env.RATE_PER_MINUTE || "20", 10)) return false;
  await env.RATE.put(key, String(n + 1), { expirationTtl: 120 });
  return true;
}

/** Ngân sách số lần gọi YouTube mỗi ngày trên toàn máy chủ, để không bao giờ vượt hạn mức miễn phí */
async function withinDailyBudget(env) {
  if (!env.RATE || !env.DAILY_SEARCH_BUDGET) return true;
  const key = `budget:${new Date().toISOString().slice(0, 10)}`;
  const n = parseInt((await env.RATE.get(key)) || "0", 10);
  if (n >= parseInt(env.DAILY_SEARCH_BUDGET, 10)) return false;
  await env.RATE.put(key, String(n + 1), { expirationTtl: 2 * 86400 });
  return true;
}

async function fetchJson(url) {
  const res = await fetch(url);
  let body = null;
  try { body = await res.json(); } catch { /* không phải JSON */ }
  return { status: res.status, ok: res.ok, body };
}

export async function handleSearch(url, env, ctx) {
  const v = validate(url);
  if (v.error) return json({ error: v.error }, 400);
  if (!env.YOUTUBE_API_KEY) return json({ error: "server_not_configured" }, 500);

  const cache = caches.default;
  const cacheKey = new Request(
    `https://cache.moodify.invalid/search?q=${encodeURIComponent(v.q.toLowerCase())}&region=${v.region}&max=${v.max}`
  );
  const hit = await cache.match(cacheKey);
  if (hit) return new Response(hit.body, { status: hit.status, headers: { ...Object.fromEntries(hit.headers), "x-moodify-cache": "HIT" } });

  if (!(await withinDailyBudget(env))) return json({ error: "quotaExceeded" }, 429, { "retry-after": "3600" });

  const search = new URL(`${YT}/search`);
  search.search = new URLSearchParams({
    part: "snippet", type: "video", videoCategoryId: "10", videoEmbeddable: "true",
    maxResults: String(v.max), regionCode: v.region, q: v.q, key: env.YOUTUBE_API_KEY,
  }).toString();
  const s = await fetchJson(search.toString());
  if (isQuotaError(s.status, s.body)) return json({ error: "quotaExceeded" }, 429, { "retry-after": "3600" });
  if (!s.ok || !s.body || !Array.isArray(s.body.items)) return json({ error: "upstream_error", status: s.status }, 502);

  const ids = s.body.items.map((i) => i.id && i.id.videoId).filter(Boolean);
  let items = [];
  if (ids.length) {
    const vids = new URL(`${YT}/videos`);
    vids.search = new URLSearchParams({
      part: "snippet,contentDetails,status", id: ids.join(","), key: env.YOUTUBE_API_KEY,
    }).toString();
    const d = await fetchJson(vids.toString());
    if (isQuotaError(d.status, d.body)) return json({ error: "quotaExceeded" }, 429, { "retry-after": "3600" });
    if (!d.ok || !d.body || !Array.isArray(d.body.items)) return json({ error: "upstream_error", status: d.status }, 502);
    items = normalizeVideos(ids, d.body);
  }

  const ttl = items.length ? CACHE_SECONDS : NEGATIVE_CACHE_SECONDS;
  const response = json({ items }, 200, { "cache-control": `public, max-age=${ttl}`, "x-moodify-cache": "MISS" });
  ctx.waitUntil(cache.put(cacheKey, response.clone()));
  return response;
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405);
    if (url.pathname === "/health") return json({ ok: true });
    // Mã thông báo chung chỉ là rào cản nhẹ vì nó nằm trong ứng dụng; bảo vệ thật sự là giới hạn tốc độ và ngân sách.
    if (env.APP_TOKEN && request.headers.get("x-moodify-token") !== env.APP_TOKEN) return json({ error: "unauthorized" }, 401);
    if (url.pathname !== "/search") return json({ error: "not_found" }, 404);
    if (!(await rateLimit(env, request))) return json({ error: "rate_limited" }, 429, { "retry-after": "60" });
    return handleSearch(url, env, ctx);
  },
};
