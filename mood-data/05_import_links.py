"""Nhập link YouTube do bạn tự dán vào catalog.csv (không cần khóa API, không tốn hạn mức).

Cách dùng:
  1. Mở links.csv, dán link YouTube của từng bài vào cột url (chấp nhận link đầy đủ, youtu.be, embed, shorts hoặc chỉ mã 11 ký tự).
  2. Chạy:  python 05_import_links.py            (mặc định links.csv -> ../App/catalog.csv)
     hoặc:  python 05_import_links.py links.csv đường/dẫn/catalog.csv
  3. Nên chạy tiếp 04_verify_embeds.py để loại video không nhúng được.
"""
import csv
import re
import sys

PATTERNS = [
    r"[?&]v=([A-Za-z0-9_-]{11})",
    r"youtu\.be/([A-Za-z0-9_-]{11})",
    r"/embed/([A-Za-z0-9_-]{11})",
    r"/shorts/([A-Za-z0-9_-]{11})",
    r"^([A-Za-z0-9_-]{11})$",
]


def video_id(url):
    url = url.strip()
    for p in PATTERNS:
        m = re.search(p, url)
        if m:
            return m.group(1)
    return None


def main():
    links_path = sys.argv[1] if len(sys.argv) > 1 else "links.csv"
    cat_path = sys.argv[2] if len(sys.argv) > 2 else "../App/catalog.csv"
    with open(links_path, newline="", encoding="utf-8") as f:
        links = {r["id"]: r["url"] for r in csv.DictReader(f) if r.get("url", "").strip()}
    with open(cat_path, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        header, rows = reader.fieldnames, list(reader)

    updated, bad = 0, []
    for r in rows:
        url = links.get(r["id"])
        if not url:
            continue
        vid = video_id(url)
        if vid:
            r["youtubeID"] = vid
            updated += 1
        else:
            bad.append(r["title"])

    with open(cat_path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=header)
        w.writeheader()
        w.writerows(rows)
    print(f"Đã cập nhật {updated} bài.")
    if bad:
        print("Không đọc được link của:", ", ".join(bad))
    left = sum(1 for r in rows if not r["youtubeID"])
    print(f"Còn {left} bài chưa có YouTube ID (các bài này sẽ chạy mô phỏng, không có tiếng).")


if __name__ == "__main__":
    main()
