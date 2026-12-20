import argparse
import os
import re
import sys

import mutagen

from music_tagger import process_single_file

AUDIO_EXTENSIONS = {".mp3", ".flac", ".ape", ".ogg", ".m4a", ".wav"}
DEFAULT_PATTERN = re.compile(r"^\s*(?P<artist>.+?)\s*[-_]\s*(?P<title>.+?)\s*$")


def tagged_value(audio, name):
    if audio is None or not getattr(audio, "tags", None):
        return ""
    value = audio.tags.get(name)
    if isinstance(value, (list, tuple)):
        value = value[0] if value else ""
    return str(value or "").strip()


def metadata(file_path):
    try:
        audio = mutagen.File(file_path, easy=True)
    except Exception:
        return "", "", ""
    title = tagged_value(audio, "title")
    artist = tagged_value(audio, "artist")
    album = tagged_value(audio, "album")
    if title and artist:
        return artist, title, album
    stem = os.path.splitext(os.path.basename(file_path))[0]
    match = DEFAULT_PATTERN.match(stem)
    if not match:
        return "", "", album
    return match.group("artist").strip(), match.group("title").strip(), album


def files(root):
    for directory, directories, names in os.walk(root):
        directories.sort()
        for name in sorted(names):
            if os.path.splitext(name)[1].lower() in AUDIO_EXTENSIONS:
                yield os.path.join(directory, name)


def main():
    parser = argparse.ArgumentParser(description="Music-Tagger 曲库批处理入口")
    parser.add_argument("--library", required=True)
    parser.add_argument("--offset", type=int, default=0)
    parser.add_argument("--limit", type=int, default=10)
    parser.add_argument("--network", action="store_true")
    parser.add_argument("--clear-tags", action="store_true")
    parser.add_argument("--rename", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if args.offset < 0 or args.limit <= 0:
        parser.error("offset 必须不小于 0，limit 必须大于 0")
    root = os.path.abspath(args.library)
    if not os.path.isdir(root):
        parser.error(f"曲库目录不存在: {root}")

    all_files = list(files(root))
    selected = all_files[args.offset:args.offset + args.limit]
    success = failed = skipped = 0
    config = {
        "clean_noise": True,
        "rename_files": args.rename,
        "clear_tags": args.clear_tags,
        "use_network": args.network,
        "dry_run": args.dry_run,
    }
    for file_path in selected:
        artist, title, album = metadata(file_path)
        if not artist or not title:
            print(f"[跳过] {file_path} (无法从标签或文件名提取艺术家和歌曲名)")
            skipped += 1
            continue
        try:
            if process_single_file(file_path, os.path.basename(file_path), artist, title, config):
                if album and not args.dry_run:
                    audio = mutagen.File(file_path, easy=True)
                    if audio is not None:
                        audio["album"] = [album]
                        audio.save()
                success += 1
            else:
                failed += 1
        except Exception as error:
            print(f"[失败] {file_path}: {error}", file=sys.stderr)
            failed += 1
    print(f"处理范围 {args.offset}-{args.offset + len(selected) - 1} / {len(all_files)}")
    print(f"成功: {success} | 失败: {failed} | 跳过: {skipped}")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
