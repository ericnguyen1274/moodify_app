"""Bước 1: gắn nhãn valence-arousal cho từng bài trong songs.csv bằng LLM.

Chạy:   python 01_label_va.py
Cần:    biến môi trường ANTHROPIC_API_KEY
Kết quả: labeled.csv (title, artist, valence, arousal, confidence, tags, year, youtubeID)
Chạy lại được: bài nào đã có trong labeled.csv sẽ được bỏ qua.
"""
import csv
import os
import sys
import time

from anthropic import Anthropic

MODEL = os.environ.get("LABEL_MODEL", "claude-sonnet-5-5")
BATCH = 20
IN_FILE, OUT_FILE = "songs.csv", "labeled.csv"

PROMPT = """Bạn gắn nhãn cảm xúc âm nhạc theo mô hình valence-arousal.
- valence: -1 (rất nặng nề, buồn) đến +1 (rất tích cực, nhẹ lòng)
- arousal: -1 (rất tĩnh, chậm, êm) đến +1 (rất nhiều năng lượng, dồn dập)
- confidence: 0 đến 1, mức bạn chắc chắn về bài đó (thấp nếu bạn không biết bài này)

Mỗi bài một dòng, đúng định dạng: STT|valence|arousal|confidence
Không giải thích, không thêm chữ nào khác. Dùng dấu chấm cho số thập phân.

Danh sách:
{items}"""


def read_rows(path):
    with open(path, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def parse(text, n):
    out = {}
    for line in text.strip().splitlines():
        parts = [p.strip() for p in line.split("|")]
        if len(parts) != 4:
            continue
        try:
            idx = int(parts[0].rstrip("."))
            v, a, c = float(parts[1]), float(parts[2]), float(parts[3])
        except ValueError:
            continue
        if 1 <= idx <= n:
            out[idx] = (max(-1.0, min(1.0, v)), max(-1.0, min(1.0, a)), max(0.0, min(1.0, c)))
    return out


def ask(client, batch):
    items = "\n".join(f"{i}. {r['title']} - {r['artist']}" for i, r in enumerate(batch, 1))
    for attempt in range(3):
        try:
            msg = client.messages.create(
                model=MODEL,
                max_tokens=1000,
                messages=[{"role": "user", "content": PROMPT.format(items=items)}],
            )
            return parse(msg.content[0].text, len(batch))
        except Exception as e:  # noqa: BLE001
            print(f"  lỗi lần {attempt + 1}: {e}", file=sys.stderr)
            time.sleep(3 * (attempt + 1))
    return {}


def main():
    if "ANTHROPIC_API_KEY" not in os.environ:
        sys.exit("Thiếu biến môi trường ANTHROPIC_API_KEY")
    songs = read_rows(IN_FILE)
    done = set()
    if os.path.exists(OUT_FILE):
        with open(OUT_FILE, encoding="utf-8") as fh:
            head = fh.readline()
            if "tags" not in head or "youtubeID" not in head:
                sys.exit("labeled.csv cũ thiếu cột tags/year. Hãy xóa labeled.csv rồi chạy lại.")
        done = {(r["title"], r["artist"]) for r in read_rows(OUT_FILE)}
    todo = [s for s in songs if (s["title"], s["artist"]) not in done]
    print(f"{len(songs)} bài, đã có {len(done)}, còn {len(todo)}")

    client = Anthropic()
    new_file = not os.path.exists(OUT_FILE)
    with open(OUT_FILE, "a", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        if new_file:
            w.writerow(["title", "artist", "valence", "arousal", "confidence", "tags", "year", "youtubeID"])
        for start in range(0, len(todo), BATCH):
            batch = todo[start:start + BATCH]
            result = ask(client, batch)
            for i, s in enumerate(batch, 1):
                if i in result:
                    v, a, c = result[i]
                    w.writerow([s["title"], s["artist"], f"{v:.2f}", f"{a:.2f}", f"{c:.2f}", s.get("tags") or "", s.get("year") or "", s.get("youtubeID") or ""])
            f.flush()
            print(f"  xong {min(start + BATCH, len(todo))}/{len(todo)}")


if __name__ == "__main__":
    main()
