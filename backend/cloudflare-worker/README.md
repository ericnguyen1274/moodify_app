# Moodify YouTube proxy (Cloudflare Worker)

Giữ khóa YouTube Data API trên máy chủ để ứng dụng không bao giờ chứa khóa. Cache kết quả 7 ngày, giới hạn tốc độ và ngân sách mỗi ngày.

## API
`GET /search?q=<từ khóa>&region=VN&max=6` (header `x-moodify-token` nếu đã đặt `APP_TOKEN`)

```json
{ "items": [ { "videoID": "…", "title": "…", "channelTitle": "…", "publishedAt": "…",
               "embeddable": true, "isPublic": true, "durationSeconds": 203,
               "blockedRegions": [], "allowedRegions": null } ] }
```
Lỗi: `400` tham số sai · `401` sai mã thông báo · `429` hết hạn mức hoặc vượt tốc độ (`quotaExceeded` / `rate_limited`) · `502` YouTube lỗi · `500` chưa cấu hình khóa.
Thiếu thông tin `embeddable` thì trả về `false` (không giả định video nhúng được).

## Triển khai
```bash
npm install
npx wrangler secret put YOUTUBE_API_KEY
npx wrangler secret put APP_TOKEN          # tùy chọn
npx wrangler deploy
```
Giới hạn tốc độ theo IP và ngân sách ngày cần một KV namespace:
```bash
npx wrangler kv namespace create RATE      # dán id vào wrangler.toml (phần [[kv_namespaces]] đang được chú thích)
```
Chỉnh `RATE_PER_MINUTE` và `DAILY_SEARCH_BUDGET` trong `wrangler.toml`. Mỗi lần cache trượt tốn ~101 đơn vị hạn mức YouTube.

## Chạy thử cục bộ
```bash
npm test                                    # 9 test, YouTube được giả lập
echo 'YOUTUBE_API_KEY=...' > .dev.vars      # file này nằm trong .gitignore
npx wrangler dev
curl 'http://localhost:8787/search?q=Levitating%20Dua%20Lipa%20Official%20Audio'
```

## Bảo mật: nói thẳng
* `APP_TOKEN` nằm trong ứng dụng nên **chỉ là rào cản nhẹ**, ai tháo ứng dụng ra đều lấy được. Bảo vệ thật sự là cache, giới hạn tốc độ,
  ngân sách ngày và việc khóa API nằm trên máy chủ (khóa bị lộ thì chỉ cần xoay khóa, không phải phát hành lại app).
* Máy chủ thấy địa chỉ IP và từ khóa tìm kiếm (tên bài, nghệ sĩ). Nó **không** nhận dữ liệu cảm xúc, lịch sử hay bài đã thích.
* Cần chống lạm dụng mạnh hơn thì thêm Cloudflare WAF/Turnstile hoặc Apple App Attest.
