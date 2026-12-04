"""Bước 2: dựng catalog.csv từ labeled.csv.

MẶC ĐỊNH KHÔNG CẦN YOUTUBE: catalog không phụ thuộc việc bạn nhập YouTube ID cho từng bài. Bài nào chưa có ID thì
ứng dụng tự tìm video trên YouTube lúc phát (qua máy chủ trung gian) và lưu cache trên máy người dùng.
Nếu bài đã có ID (ví dụ từ 06_import_youtube.py) thì ID được giữ lại và app dùng làm lựa chọn ưu tiên.

Chạy:                    python 02_find_youtube.py
Tìm sẵn ID (tùy chọn):   SEARCH=1 python 02_find_youtube.py      (cần YOUTUBE_API_KEY, tốn hạn mức tìm kiếm)

Kết quả:
  catalog.csv         id, title, artist, youtubeID (có thể trống), valence, arousal, tags, year, lastSearchDate
  low_confidence.csv  bài có độ tin cậy gắn nhãn thấp, để bạn xem tay (không đưa vào catalog)
Chạy lại được: bài đã có trong catalog.csv sẽ được bỏ qua.
"""
import csv
import datetime
import hashlib
import os
import sys

IN_FILE, OUT_FILE, LOW_FILE = "labeled.csv", "catalog.csv", "low_confidence.csv"
MIN_CONF = float(os.environ.get("MIN_CONF", "0.3"))
SEARCH = os.environ.get("SEARCH", "0") == "1"
HEADER = ["id", "title", "artist", "youtubeID", "valence", "arousal", "tags", "year", "lastSearchDate"]


def read_rows(path):
    with open(path, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def song_id(title, artist):
    return "t" + hashlib.sha1(f"{title}|{artist}".lower().encode("utf-8")).hexdigest()[:10]


def find_video(yt, title, artist):
    res = yt.search().list(
        q=f"{title} {artist} Official Audio",
        part="snippet",
        type="video",
        videoCategoryId="10",      # Music
        videoEmbeddable="true",    # chỉ lấy video cho phép nhúng vào trình phát chính thức
        maxResults=1,
    ).execute()
    items = res.get("items", [])
    return items[0]["id"]["videoId"] if items else None


def build_client():
    if "YOUTUBE_API_KEY" not in os.environ:
        sys.exit("SEARCH=1 cần biến môi trường YOUTUBE_API_KEY")
    from googleapiclient.discovery import build   # chỉ nạp khi thật sự cần tìm kiếm
    return build("youtube", "v3", developerKey=os.environ["YOUTUBE_API_KEY"])


def main():
    labeled = read_rows(IN_FILE)
    if os.path.exists(OUT_FILE):
        with open(OUT_FILE, encoding="utf-8") as fh:
            if "lastSearchDate" not in fh.readline():
                sys.exit("catalog.csv cũ thiếu cột lastSearchDate. Hãy xóa catalog.csv rồi chạy lại.")
    done = {r["id"] for r in read_rows(OUT_FILE)} if os.path.exists(OUT_FILE) else set()

    yt = build_client() if SEARCH else None
    searching = SEARCH
    today = datetime.date.today().isoformat()
    new_cat, new_low = not os.path.exists(OUT_FILE), not os.path.exists(LOW_FILE)
    added = with_id = searched = 0

    with open(OUT_FILE, "a", newline="", encoding="utf-8") as fc, \
         open(LOW_FILE, "a", newline="", encoding="utf-8") as fl:
        wc, wl = csv.writer(fc), csv.writer(fl)
        if new_cat:
            wc.writerow(HEADER)
        if new_low:
            wl.writerow(["title", "artist", "valence", "arousal", "confidence"])

        for r in labeled:
            sid = song_id(r["title"], r["artist"])
            if sid in done:
                continue
            if float(r["confidence"]) < MIN_CONF:
                wl.writerow([r["title"], r["artist"], r["valence"], r["arousal"], r["confidence"]])
                continue

            vid = (r.get("youtubeID") or "").strip()
            searched_at = ""
            if not vid and searching:
                try:
                    vid = find_video(yt, r["title"], r["artist"]) or ""
                    searched_at = today
                    searched += 1
                except Exception as e:   # noqa: BLE001
                    if "quota" in str(e).lower() or "403" in str(e):
                        print("Hết hạn mức YouTube API hôm nay. Các bài còn lại được ghi không có ID (app sẽ tự tìm).")
                        searching = False
                    else:
                        print(f"  lỗi với '{r['title']}': {e}", file=sys.stderr)

            wc.writerow([sid, r["title"], r["artist"], vid, r["valence"], r["arousal"],
                         r.get("tags") or "", r.get("year") or "", searched_at])
            fc.flush()
            added += 1
            with_id += 1 if vid else 0

    print(f"Đã thêm {added} bài vào {OUT_FILE}: {with_id} bài có sẵn ID, {added - with_id} bài để app tự tìm trên YouTube.")
    if SEARCH:
        print(f"Đã tìm sẵn {searched} bài.")


if __name__ == "__main__":
    main()
