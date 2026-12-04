"""Bước 4: kiểm tra từng video trong catalog.csv có thật sự phát được trong app không.

Dùng videos.list của YouTube Data API: 1 đơn vị hạn mức cho mỗi 50 video (rất rẻ).
Loại các video: không cho nhúng, không công khai, bị chặn ở quốc gia của bạn, hoặc đã bị xóa.

Chạy:   python 04_verify_embeds.py        (cần biến môi trường YOUTUBE_API_KEY)
Nhiều quốc gia cùng lúc (loại bài nếu bị chặn ở BẤT KỲ nước nào):
         REGIONS=VN,US,GB,AU python 04_verify_embeds.py   (mặc định VN)
Kết quả: catalog.csv được lọc lại, các bài bị loại ghi vào removed.csv (kèm lý do).
"""
import csv
import os
import sys

from googleapiclient.discovery import build

FILE, REMOVED = "catalog.csv", "removed.csv"
REGIONS = [r.strip().upper() for r in os.environ.get("REGIONS", os.environ.get("REGION", "VN")).split(",") if r.strip()]


def problem(item):
    st, cd = item.get("status", {}), item.get("contentDetails", {})
    if not st.get("embeddable", False):
        return "không cho nhúng"
    if st.get("privacyStatus") != "public":
        return f"không công khai ({st.get('privacyStatus')})"
    rr = cd.get("regionRestriction", {})
    for region in REGIONS:
        if region in rr.get("blocked", []):
            return f"bị chặn ở {region}"
        if "allowed" in rr and region not in rr["allowed"]:
            return f"không có ở {region}"
    return None


def main():
    if "YOUTUBE_API_KEY" not in os.environ:
        sys.exit("Thiếu biến môi trường YOUTUBE_API_KEY")
    with open(FILE, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        header, rows = reader.fieldnames, list(reader)

    yt = build("youtube", "v3", developerKey=os.environ["YOUTUBE_API_KEY"])
    ids = [r["youtubeID"] for r in rows if r["youtubeID"]]
    status = {}
    for i in range(0, len(ids), 50):
        chunk = ids[i:i + 50]
        res = yt.videos().list(part="status,contentDetails", id=",".join(chunk)).execute()
        for item in res.get("items", []):
            status[item["id"]] = problem(item)
        for vid in chunk:
            status.setdefault(vid, "video không còn tồn tại")

    keep, removed = [], []
    for r in rows:
        why = status.get(r["youtubeID"]) if r["youtubeID"] else None
        (removed if why else keep).append((r, why))

    with open(FILE, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=header)
        w.writeheader()
        w.writerows(r for r, _ in keep)
    with open(REMOVED, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["title", "artist", "youtubeID", "lý do"])
        for r, why in removed:
            w.writerow([r["title"], r["artist"], r["youtubeID"], why])
    print(f"Giữ {len(keep)} bài, loại {len(removed)} bài (xem {REMOVED}).")


if __name__ == "__main__":
    main()
