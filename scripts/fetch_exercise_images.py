#!/usr/bin/env python3
"""종목 썸네일을 받아 앱 에셋으로 저장한다.

docs/data/exercises.csv의 source_id로 free-exercise-db(Unlicense, 퍼블릭 도메인)의
시작 자세 사진(0.jpg)을 받아, 가로 MAX_PX로 줄여 app/assets/exercises/<code>.jpg에 둔다.
파일 이름이 종목 code라서 서버 ID와 상관없다. 종목 CSV를 바꾸면 다시 실행한다.

줄이기는 macOS 기본 도구 sips를 쓴다 (추가 설치 없음).

    python3 scripts/fetch_exercise_images.py          # 없는 파일만 받기
    python3 scripts/fetch_exercise_images.py --force  # 모두 다시 받기
"""
import csv
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CSV_PATH = ROOT / "docs" / "data" / "exercises.csv"
OUT_DIR = ROOT / "app" / "assets" / "exercises"
SOURCE_URL = "https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/exercises/{id}/0.jpg"
MAX_PX = 240
JPEG_QUALITY = 70


def main() -> int:
    force = "--force" in sys.argv[1:]
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    with CSV_PATH.open(encoding="utf-8") as f:
        rows = list(csv.DictReader(f))

    codes = {row["code"] for row in rows}
    failed = []
    for row in rows:
        code, source_id = row["code"], (row["source_id"] or "").strip()
        out = OUT_DIR / f"{code}.jpg"
        if out.exists() and not force:
            continue
        if not source_id:
            failed.append(f"{code}: source_id 없음")
            continue
        try:
            with urllib.request.urlopen(SOURCE_URL.format(id=source_id), timeout=20) as res:
                data = res.read()
        except Exception as e:  # noqa: BLE001 - 어떤 실패든 목록에 남기고 계속
            failed.append(f"{code}: 받기 실패 ({e})")
            continue
        with tempfile.NamedTemporaryFile(suffix=".jpg") as tmp:
            tmp.write(data)
            tmp.flush()
            subprocess.run(
                ["sips", "-Z", str(MAX_PX), "-s", "format", "jpeg",
                 "-s", "formatOptions", str(JPEG_QUALITY), tmp.name, "--out", str(out)],
                check=True, capture_output=True,
            )
        print(f"저장: {out.relative_to(ROOT)}")

    # CSV에서 빠진 종목의 사진은 지운다 (앱에 쓰지 않는 파일이 남지 않게)
    for path in OUT_DIR.glob("*.jpg"):
        if path.stem not in codes:
            path.unlink()
            print(f"삭제: {path.relative_to(ROOT)}")

    if failed:
        print("실패:\n  " + "\n  ".join(failed), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
