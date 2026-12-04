# Moodify

Ứng dụng iPhone nghe nhạc theo cảm xúc (valence-arousal). Phân tích nội dung chữ và lưu lịch sử trên máy.
Nguồn nhạc là **YouTube**: người dùng có thể nhập tâm trạng để Moodify tạo từ khóa tìm nhạc, hoặc tìm bài trực tiếp bằng ô tìm kiếm.
Kết quả tìm kiếm YouTube được lọc nhanh bằng Trie và phát bằng trình phát YouTube chính thức; người dùng không cần nhập YouTube ID.

Model cảm xúc giọng nói (~89 MB) được lưu bằng **Git LFS**. Cài Git LFS trước khi clone để tải đủ weights:
```bash
brew install git-lfs
git lfs install
git clone https://github.com/ericnguyen1274/moodify_app.git
```

## Cấu trúc

| Thư mục | Nội dung |
|---|---|
| `App/` | Các màn hình SwiftUI, `PlaybackService` (WKWebView + IFrame Player API), `CatalogStore`, `catalog.csv` |
| `MoodifyCore/` | Swift Package: dữ liệu, gợi ý, tìm kiếm trie, **`YouTubeSearchService`**, xếp hạng, cache, test |
| `backend/cloudflare-worker/` | Máy chủ trung gian giữ khóa YouTube API (Cloudflare Worker) + test |
| `mood-data/` | Script Python dựng catalog (gắn nhãn V-A, nhập bài từ YouTube) |
| `Config/` | File `.xcconfig` nạp cấu hình vào Info.plist lúc build |

## Luồng chọn video cho một bài hát

```
Bài được phát (người dùng đã chạm vào)
 1. Video người dùng đã chọn / đã phát thành công trước đó (cache)  ─┐
 2. youtubeID trong catalog.csv (nếu có và chưa từng báo lỗi)        ├─ không tốn lượt tìm kiếm
 3. Kết quả tìm kiếm đã cache (7 ngày)                              ─┘
 4. Gọi máy chủ trung gian: search.list + videos.list  →  chấm điểm  →  cache
        ↓
 Chọn video điểm cao nhất, đủ giống tên bài  →  nạp vào trình phát YouTube
        ↓ (nếu chưa đủ chắc: hỏi người dùng chọn)   ↓ (nếu lỗi: thông báo, Thử lại / Xem kết quả khác / Bài tiếp theo)
```

* Từ khóa tìm: `Tên bài + Nghệ sĩ + Official Audio`, danh mục Âm nhạc, chỉ video cho phép nhúng.
* **Loại cứng**: không nhúng được, không công khai, bị chặn ở quốc gia của người dùng, hoặc **thiếu thông tin nhúng** (không giả định là phát được).
* **Chấm điểm** (`YouTubeRanker`): khớp tên bài, khớp nghệ sĩ, tiêu đề ghi Official Audio/Video, kênh trùng tên nghệ sĩ hoặc kênh "- Topic",
  trừ điểm cho cover/remix/karaoke/live/lyrics…, thời lượng bất thường, và video **từng báo lỗi**. **Không dùng lượt xem.**
  Moodify chỉ ghi lại bằng chứng ("Tiêu đề ghi Official Audio", "Kênh trùng tên nghệ sĩ"), **không khẳng định video là chính thức**.
* Nếu không video nào khớp tên bài ≥ 60%, app **không tự chọn** mà hiện danh sách cho người dùng chọn.
* Video lỗi khi phát: **không tự chuyển bài**. App ghi nhớ video đó (30 ngày), báo lỗi thân thiện và để người dùng chọn.

## Tìm bài trực tiếp trên YouTube

Trong **Không gian riêng tư → Tự chọn bài hát**, người dùng nhập ít nhất 2 ký tự. App đợi 450 ms sau lần gõ cuối rồi tìm qua Cloudflare Worker,
lưu kết quả vào cache 7 ngày và dựng Trie từ tiêu đề/kênh YouTube để lọc kết quả, gợi ý hoàn thành từ và chọn bài nhanh.
Video đã chọn được phát bằng ID lấy từ kết quả YouTube; không cần có bài đó trong `catalog.csv`.
Tìm kiếm cần cấu hình YouTube Data API và Worker như ở các bước bên dưới. Việc tìm khi gõ có giới hạn theo hạn mức, nên app debounce và cache truy vấn.

Khi tạo playlist từ tâm trạng bằng chữ, Moodify chỉ gửi từ khóa tìm nhạc tổng quát được tạo từ điểm cảm xúc qua Worker; không gửi nguyên văn chia sẻ của người dùng.
`catalog.csv` vẫn được dùng cho playlist thể loại và một số gợi ý bài tương tự; nó không còn là nguồn bắt buộc cho tìm bài trực tiếp hoặc playlist tạo từ tâm trạng.

### Phân tích ngữ điệu giọng nói

Ở màn hình **Hôm nay bạn thế nào?**, chạm **Phân tích giọng nói** để ghi âm 3 giây. App chuyển âm thanh thành mono 16 kHz và chạy model **emotion2vec+ base (bản Core ML 8-bit)** hoàn toàn trên thiết bị; không chép lời, không lưu file ghi âm và không gửi âm thanh lên mạng. Kết quả là dự đoán sắc thái (ví dụ vui/buồn), sau đó người dùng có thể chỉnh trên quả cầu trước khi tạo playlist.

Model yêu cầu **iOS 18 trở lên**; các chức năng khác vẫn hỗ trợ iOS 17. Bản model có trong `App/Models/Emotion2Vec8bit.mlmodelc` (89 MB). Model được phát hành theo FunASR Model Open Source License Agreement; xem `App/Models/Emotion2Vec-MODEL_LICENSE`. Khi phân phối, giữ tên emotion2vec+ và ghi công Ziyang Ma et al., [emotion2vec+ base](https://huggingface.co/emotion2vec/emotion2vec_plus_base), bài báo [arXiv:2312.15185](https://arxiv.org/abs/2312.15185). Điều khoản nêu model dùng cho mục đích tham khảo/học tập; cần rà soát pháp lý trước khi phát hành sản phẩm. Độ chính xác riêng cho tiếng Việt chưa được xác nhận, vì vậy kết quả chỉ là gợi ý, không phải đánh giá sức khỏe.

## Những phần BẮT BUỘC cấu hình bên ngoài

| # | Việc | Ở đâu | Ghi chú |
|---|---|---|---|
| 1 | Khóa **YouTube Data API v3** | Google Cloud Console | Chỉ nằm trên máy chủ trung gian (và máy bạn khi dev) |
| 2 | **Cloudflare Worker** (máy chủ trung gian) | `backend/cloudflare-worker/` | Cần tài khoản Cloudflare (gói miễn phí đủ để thử) |
| 3 | `YOUTUBE_PROXY_HOST`, `YOUTUBE_PROXY_TOKEN` | `Config/Local.release.xcconfig` | Không đưa lên Git |
| 4 | (Tùy chọn) Máy chủ tĩnh chứa `catalog.csv` | GitHub Pages / Cloudflare Pages | Điền `CatalogConfig.remoteURL` để cập nhật bài không cần ra bản app mới |
| 5 | (Tùy chọn) Khóa Anthropic | Biến môi trường `ANTHROPIC_API_KEY` | Chỉ cho `mood-data/01_label_va.py` |
| 6 | Apple Developer Program | developer.apple.com | Để chạy trên iPhone thật lâu dài và phát hành |

Nếu **không cấu hình mục 1–3**, app vẫn chạy nhưng bài chưa có ID sẽ báo "Ứng dụng chưa được cấu hình dịch vụ tìm kiếm YouTube". Bài có sẵn `youtubeID` trong catalog vẫn phát được.

## Bước 1. Khóa YouTube Data API
1. Vào https://console.cloud.google.com, tạo project.
2. **APIs & Services → Library**, bật **YouTube Data API v3**.
3. **Credentials → Create credentials → API key**. Đặt **API restrictions** = chỉ YouTube Data API v3.
4. Hạn mức mặc định **10.000 đơn vị/ngày**; mỗi lần cache trượt tốn khoảng **101 đơn vị** (search 100 + videos 1), tức khoảng 95 lần tìm mới mỗi ngày
   cho toàn bộ người dùng. Cache và `DAILY_SEARCH_BUDGET` giữ bạn dưới mức đó. Cần nhiều hơn thì xin tăng hạn mức trong Cloud Console.

## Bước 2. Máy chủ trung gian
Xem `backend/cloudflare-worker/README.md`. Tóm tắt:
```bash
cd backend/cloudflare-worker
npm install
npx wrangler secret put YOUTUBE_API_KEY     # dán khóa ở Bước 1
npx wrangler secret put APP_TOKEN           # tùy chọn: chuỗi bí mật ngẫu nhiên
npx wrangler deploy                          # in ra địa chỉ dạng moodify-youtube-proxy.<tên bạn>.workers.dev
```

## Bước 3. Cấu hình ứng dụng
```bash
cp Config/Local.release.xcconfig.example Config/Local.release.xcconfig   # bản Release/TestFlight
cp Config/Local.xcconfig.example Config/Local.xcconfig                   # bản Debug
# sửa YOUTUBE_PROXY_HOST (chỉ tên miền, KHÔNG có https://) và YOUTUBE_PROXY_TOKEN
brew install xcodegen
xcodegen
open Moodify.xcodeproj
```
Cấu hình được nạp vào Info.plist (`MoodifyYouTubeProxyHost`, `MoodifyProxyToken`, `MoodifyRegionCode`) lúc build.
**Bản Release không bao giờ nhận khóa API** (`Config/Release.xcconfig` đặt `YOUTUBE_API_KEY` rỗng sau cùng, và code bỏ qua khóa trực tiếp ngoài DEBUG).

### Chế độ phát triển nhanh (chưa có Worker)
Trong `Config/Local.xcconfig` điền `YOUTUBE_API_KEY = AIza...`: bản **Debug** gọi thẳng YouTube Data API bằng khóa của bạn. Chỉ để thử nghiệm.
Khóa nằm trong file bị `.gitignore`, nhưng bản Debug trên máy bạn có chứa nó, nên **không phát bản Debug cho người khác**.

## Catalog cho playlist theo tâm trạng
`catalog.csv`: `id,title,artist,youtubeID,valence,arousal,tags,year,lastSearchDate` — `youtubeID` và `lastSearchDate` có thể trống.
```bash
cd mood-data && python3.11 -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt
export ANTHROPIC_API_KEY=...                  # cho bước gắn nhãn V-A
python 01_label_va.py                         # songs.csv  → labeled.csv   (gắn valence/arousal bằng LLM)
python 02_find_youtube.py                     # labeled.csv → catalog.csv   (MẶC ĐỊNH không cần YouTube)
cp catalog.csv ../App/catalog.csv
```
Tùy chọn:
* `python 06_import_youtube.py` (cần `YOUTUBE_API_KEY`): thêm bài từ bảng xếp hạng YouTube theo quốc gia và playlist vào `songs.csv`, kèm sẵn ID đã kiểm tra.
* `SEARCH=1 python 02_find_youtube.py`: tìm sẵn ID cho catalog (tốn hạn mức; thường không cần vì app tự tìm và cache).
* `python 04_verify_embeds.py` (`REGIONS=VN,US,GB`): loại video bị chặn hoặc không nhúng được trong các quốc gia bạn nhắm tới.
* `python 05_import_links.py`: nhập link YouTube bạn tự chọn cho một số bài.

## Kiểm thử
```bash
cd MoodifyCore && swift test                  # hoặc mở Package.swift trong Xcode rồi ⌘U
cd backend/cloudflare-worker && npm test      # 9 test cho Worker (không cần mạng, YouTube được giả lập)
```
Các test Swift (`YouTubeSearchTests.swift`) bao phủ: bài có/không có ID, nhiều video cùng tên, video không nhúng được, thiếu thông tin nhúng,
hết hạn mức (máy chủ báo, giới hạn theo ngày trên máy), mất mạng, JSON hỏng, không có kết quả (cache âm), người dùng đổi video,
mở lại bài đã nghe không gọi API, cache lưu qua các lần mở và hết hạn đúng hạn, xếp hạng và ánh xạ mã lỗi trình phát.

Kịch bản kiểm tay trên iPhone (những thứ test tự động không chạm tới):
1. Chọn một bài chưa có ID → thấy "Đang tìm trên YouTube…" → "Đang tải video…" → "Đang phát".
2. Mở lại bài đó → phát ngay, không có lượt tìm mới (xem log Worker hoặc dùng `x-moodify-cache`).
3. Bấm **Kết quả khác** → chọn video khác → lần sau bài này dùng video bạn chọn.
4. Bật chế độ máy bay → phát một bài mới → thông báo mạng + nút **Thử lại**.
5. Chọn một video đã tắt nhúng (dùng ID thử) → thông báo lỗi, **không tự nhảy bài**, video được ghi nhớ là lỗi.
6. Rời app hoặc khóa màn hình → nhạc dừng (YouTube không cho phát nền).

## Tuân thủ YouTube
* Dùng đúng YouTube IFrame Player API trong WKWebView. **Không** trích xuất luồng audio, **không** tải nhạc về máy, **không** phát khi trình phát bị ẩn.
* Trình phát luôn hiện rõ, kích thước 200×200, chỉ bị phủ khi chưa có video nào đang phát.
* Chỉ phát sau khi người dùng chạm chọn bài (hoặc tiếp tục danh sách người dùng đã bắt đầu).
* Trước khi phát hành, đọc **YouTube API Services Terms of Service** và **Developer Policies**, đặc biệt nếu app thu phí hoặc có quảng cáo; nên nhờ người am hiểu pháp lý kiểm tra.

## Xử lý sự cố
| Hiện tượng | Nguyên nhân thường gặp |
|---|---|
| "Chưa được cấu hình dịch vụ tìm kiếm" | Chưa điền `YOUTUBE_PROXY_HOST` (hoặc chạy lại `xcodegen` sau khi sửa xcconfig) |
| "Hết lượt tìm kiếm" | Worker trả 429 (ngân sách ngày/giới hạn tốc độ) hoặc đã đủ `dailySearchLimit` trên máy; app tạm ngừng gọi 1 giờ |
| Mã lỗi 152/153 | Nguồn phát bị YouTube từ chối; app tự thử 3 `origin` khác nhau (xem `PlaybackService.origins`) |
| Mã lỗi 101/150 | Chủ video tắt nhúng; video được ghi nhớ là lỗi, hãy chọn video khác |
| Không thấy bài trong tìm kiếm | Xem dòng "Đã nạp N bài" ở trang Tự chọn bài hát |
