"""Bước 3 (tùy chọn): so nhãn của LLM với nhãn của người nghe thật (DEAM, PMEmo...).

Chạy:   python 03_check.py reference.csv [--scale01]
reference.csv cần các cột: title, artist, valence, arousal
Thêm --scale01 nếu nhãn tham chiếu nằm trong thang 0..1 (như PMEmo); script sẽ đổi sang -1..1.
In ra sai số trung bình và độ lệch, để bạn biết LLM có đang đánh quá tích cực/tiêu cực không.
"""
import csv
import sys


def key(r):
    return (r["title"].strip().lower(), r["artist"].strip().lower())


def load(path):
    with open(path, newline="", encoding="utf-8") as f:
        return {key(r): r for r in csv.DictReader(f)}


def main():
    if len(sys.argv) < 2:
        sys.exit("Cách dùng: python 03_check.py reference.csv [--scale01]")
    scale01 = "--scale01" in sys.argv
    ref, mine = load(sys.argv[1]), load("catalog.csv")
    pairs = [(mine[k], ref[k]) for k in mine if k in ref]
    if not pairs:
        sys.exit("Không có bài nào trùng giữa catalog.csv và file tham chiếu.")

    def conv(x):
        x = float(x)
        return x * 2 - 1 if scale01 else x

    for dim in ("valence", "arousal"):
        diffs = [float(m[dim]) - conv(r[dim]) for m, r in pairs]
        mae = sum(abs(d) for d in diffs) / len(diffs)
        bias = sum(diffs) / len(diffs)
        print(f"{dim}: sai số tuyệt đối TB = {mae:.3f}, độ lệch = {bias:+.3f}  ({len(diffs)} bài trùng)")
    print("Độ lệch dương = LLM đánh cao hơn người nghe. Dùng số này để bù lại.")


if __name__ == "__main__":
    main()
