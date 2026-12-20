import argparse
import os
import sys

from music_tagger import process_single_file


def main():
    parser = argparse.ArgumentParser(description="Music-Tagger 的非交互批处理入口")
    parser.add_argument("--file", required=True)
    parser.add_argument("--artist", required=True)
    parser.add_argument("--title", required=True)
    parser.add_argument("--album", default="")
    parser.add_argument("--network", action="store_true")
    parser.add_argument("--clear-tags", action="store_true")
    args = parser.parse_args()

    file_path = os.path.abspath(args.file)
    if not os.path.isfile(file_path):
        print(f"文件不存在: {file_path}", file=sys.stderr)
        return 2
    config = {
        "clean_noise": True,
        "rename_files": False,
        "clear_tags": args.clear_tags,
        "use_network": args.network,
        "dry_run": False,
    }
    ok = process_single_file(
        file_path,
        os.path.basename(file_path),
        args.artist,
        args.title,
        config,
    )
    if not ok:
        return 1

    # Music-Tagger 负责标题、艺术家、封面和歌词。专辑字段由入库任务补齐。
    if args.album:
        import mutagen
        audio = mutagen.File(file_path, easy=True)
        if audio is not None:
            try:
                audio["album"] = [args.album]
            except KeyError:
                audio["ALBUM"] = args.album
            audio.save()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
