"""Bước 0 (mới): lấy danh sách bài THẲNG từ YouTube bằng YouTube Data API chính thức.

Có hai nguồn, cả hai đều rất rẻ (1 đơn vị hạn mức cho mỗi 50 video):
  1. Bảng xếp hạng nhạc thịnh hành theo quốc gia (videos.list, chart=mostPopular, danh mục Âm nhạc).
  2. Các playlist YouTube do bạn tự chọn, ghi trong playlists.txt (mỗi dòng: PLAYLIST_ID  tag1;tag2).

Mỗi bài đi kèm sẵn YouTube ID và đã được kiểm tra: công khai, cho phép nhúng, xem được ở Việt Nam.
Kết quả được nối vào songs.csv (bỏ trùng). Sau đó chạy tiếp 01_label_va.py rồi 02_find_youtube.py
(bài đã có ID thì 02 không tốn hạn mức tìm kiếm nữa).

Chạy:  python 06_import_youtube.py                 (cần biến môi trường YOUTUBE_API_KEY)
       CHARTS=VN,US,GB python 06_import_youtube.py   (chọn quốc gia; mặc định VN,US,GB,KR,JP,TW)
"""
import csv
import os
import re
import sys

from googleapiclient.discovery import build

SONGS = "songs.csv"
HEADER = ["title", "artist", "tags", "year", "youtubeID"]
MY_REGION = os.environ.get("REGION", "VN")           # quốc gia của người nghe
CHARTS = [c.strip().upper() for c in os.environ.get("CHARTS", "VN,US,GB,KR,JP,TW").split(",") if c.strip()]

# quốc gia của bảng xếp hạng -> nhãn dùng cho playlist có sẵn trong app
REGION_TAGS = {
    "VN": "vpop", "US": "us", "GB": "uk", "KR": "asia;kpop", "JP": "asia;jpop",
    "TW": "asia;cn", "FR": "europe", "DE": "europe", "ES": "europe", "IT": "europe",
}

NOISE = re.compile(
    r"\s*[\(\[【][^)\]】]*(official|mv|m/v|lyric|audio|video|visuali[sz]er|4k|hd|live|performance|teaser)[^)\]】]*[\)\]】]",
    re.I)
TAIL = re.compile(r"\s*[|｜]\s*(official|mv|lyric|audio|video|music video).*$", re.I)
CHANNEL_NOISE = re.compile(r"\s*(-\s*topic|vevo|official|channel)\s*$", re.I)


def clean(title, channel):
    """Cố gắng tách 'Nghệ sĩ - Tên bài' từ tiêu đề video. Chỉ là heuristic, nên xem lại songs.csv."""
    t = NOISE.sub("", title)
    t = TAIL.sub("", t).strip(" -–|")
    artist, song = CHANNEL_NOISE.sub("", channel).strip(), t
    for sep in (" - ", " – ", " | "):
        if sep in t:
            left, right = t.split(sep, 1)
            artist, song = left.strip(), right.strip()
            break
    return song, artist


def ok_for_me(item):
    st, cd = item.get("status", {}), item.get("contentDetails", {})
    if not st.get("embeddable", False) or st.get("privacyStatus") != "public":
        return False
    rr = cd.get("regionRestriction", {})
    if MY_REGION in rr.get("blocked", []):
        return False
    if "allowed" in rr and MY_REGION not in rr["allowed"]:
        return False
    return True


def row_from(item, tags):
    sn = item["snippet"]
    song, artist = clean(sn["title"], sn.get("channelTitle", ""))
    return {"title": song, "artist": artist, "tags": tags,
            "year": sn.get("publishedAt", "")[:4], "youtubeID": item["id"]}


def read_existing():
    if not os.path.exists(SONGS):
        return [], set(), set()
    with open(SONGS, newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    return rows, {r.get("youtubeID", "") for r in rows if r.get("youtubeID")}, {(r["title"].lower(), r["artist"].lower()) for r in rows}


def chart(yt, region):
    res = yt.videos().list(part="snippet,contentDetails,status", chart="mostPopular",
                           videoCategoryId="10", regionCode=region, maxResults=50).execute()
    return res.get("items", [])


def playlist_ids(yt, playlist_id):
    ids, token = [], None
    while True:
        res = yt.playlistItems().list(part="contentDetails", playlistId=playlist_id,
                                      maxResults=50, pageToken=token).execute()
        ids += [i["contentDetails"]["videoId"] for i in res.get("items", [])]
        token = res.get("nextPageToken")
        if not token:
            return ids


def videos(yt, ids):
    out = []
    for i in range(0, len(ids), 50):
        out += yt.videos().list(part="snippet,contentDetails,status", id=",".join(ids[i:i + 50])).execute().get("items", [])
    return out


def main():
    if "YOUTUBE_API_KEY" not in os.environ:
        sys.exit("Thiếu biến môi trường YOUTUBE_API_KEY")
    yt = build("youtube", "v3", developerKey=os.environ["YOUTUBE_API_KEY"])
    existing, seen_ids, seen_names = read_existing()
    new, units = [], 0

    for region in CHARTS:
        tags = REGION_TAGS.get(region, "")
        items = [i for i in chart(yt, region) if ok_for_me(i)]
        units += 1
        print(f"Bảng xếp hạng {region}: {len(items)} bài dùng được")
        new += [row_from(i, tags) for i in items]

    if os.path.exists("playlists.txt"):
        for line in open("playlists.txt", encoding="utf-8"):
            line = line.split("#")[0].strip()
            if not line:
                continue
            parts = line.split(None, 1)
            pid, tags = parts[0], (parts[1].strip() if len(parts) > 1 else "")
            ids = playlist_ids(yt, pid)
            items = [i for i in videos(yt, ids) if ok_for_me(i)]
            units += 1 + (len(ids) + 49) // 50
            print(f"Playlist {pid}: {len(items)}/{len(ids)} bài dùng được")
            new += [row_from(i, tags) for i in items]

    added = 0
    with open(SONGS, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=HEADER)
        w.writeheader()
        for r in existing:
            w.writerow({k: r.get(k, "") for k in HEADER})
        for r in new:
            key = (r["title"].lower(), r["artist"].lower())
            if r["youtubeID"] in seen_ids or key in seen_names:
                continue
            seen_ids.add(r["youtubeID"]); seen_names.add(key)
            w.writerow(r); added += 1
    print(f"Đã thêm {added} bài vào {SONGS} (khoảng {units} đơn vị hạn mức). Hãy mở file xem lại tên bài và nghệ sĩ.")


if __name__ == "__main__":
    main()
