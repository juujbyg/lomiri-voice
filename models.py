#!/usr/bin/python3
"""Downloads and removes Lomiri Voice's speech models (run by lomiri-voice.sh as root).

    models.py list <models dir>
    models.py add <lang> <models dir>
    models.py remove <lang> <models dir>

Each model is fetched over HTTPS, refused unless its size and SHA-256 match
models.json, and unpacked with every path checked (nothing outside its own
folder, no links, no more than the expected size). It lands as <models dir>/<lang>.
"""
import hashlib
import json
import os
import shutil
import sys
import tempfile
import urllib.request
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
UA = "LomiriVoice/1.0 (model download)"


def catalogue():
    with open(os.path.join(HERE, "models.json"), encoding="utf-8") as f:
        return json.load(f)["models"]


def download(m, dest):
    req = urllib.request.Request(m["url"], headers={"User-Agent": UA})
    h = hashlib.sha256()
    got = 0
    with urllib.request.urlopen(req, timeout=60) as r, open(dest, "wb") as f:
        if not r.geturl().startswith("https://"):
            raise RuntimeError("redirected away from HTTPS")
        while True:
            block = r.read(1 << 16)
            if not block:
                break
            got += len(block)
            if got > m["size"]:
                raise RuntimeError("the download is bigger than expected")
            h.update(block)
            f.write(block)
            if got * 10 // m["size"] != (got - len(block)) * 10 // m["size"]:
                print("  %d%%" % (got * 100 // m["size"]), flush=True)
    if got != m["size"] or h.hexdigest() != m["sha256"]:
        raise RuntimeError("the download doesn't match its pinned SHA-256; refused")


def unpack(zpath, m, into):
    with zipfile.ZipFile(zpath) as z:
        total = 0
        for info in z.infolist():
            name = info.filename
            parts = name.split("/")
            if name.startswith("/") or "\\" in name or ".." in parts or parts[0] != m["folder"]:
                raise RuntimeError("unsafe path in the archive: %r" % name)
            if (info.external_attr >> 16) & 0o170000 == 0o120000:
                raise RuntimeError("link in the archive: %r" % name)
            total += info.file_size
        if total > m["unpacked"]:
            raise RuntimeError("the archive unpacks bigger than expected")
        # One member at a time, each path checked again against the target folder.
        root = os.path.realpath(into)
        for info in z.infolist():
            dest = os.path.realpath(os.path.join(root, info.filename))
            if os.path.commonpath([root, dest]) != root:
                raise RuntimeError("unsafe path in the archive: %r" % info.filename)
            if info.is_dir():
                os.makedirs(dest, exist_ok=True)
                continue
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with z.open(info) as src, open(dest, "xb") as out:
                written = 0
                for block in iter(lambda: src.read(1 << 20), b""):
                    written += len(block)
                    if written > info.file_size:
                        raise RuntimeError("an archive member is bigger than it says")
                    out.write(block)
    return os.path.join(into, m["folder"])


def add(lang, models_dir):
    cat = catalogue()
    if lang not in cat:
        raise RuntimeError("no model for %r; available: %s" % (lang, " ".join(sorted(cat))))
    m = cat[lang]
    final = os.path.join(models_dir, lang)
    if os.path.isdir(final):
        print("%s (%s) is already installed" % (lang, m["name"]))
        return
    os.makedirs(models_dir, exist_ok=True)
    tmp = tempfile.mkdtemp(prefix=".add-", dir=models_dir)
    try:
        print("Downloading the %s model (%d MB) from alphacephei.com" % (m["name"], m["size"] // 1000000), flush=True)
        zpath = os.path.join(tmp, "model.zip")
        download(m, zpath)
        folder = unpack(zpath, m, tmp)
        os.chmod(tmp, 0o755)
        for root, dirs, files in os.walk(folder):
            for d in dirs:
                os.chmod(os.path.join(root, d), 0o755)
            for f in files:
                os.chmod(os.path.join(root, f), 0o644)
        os.rename(folder, final)
        print("Installed %s (%s)" % (lang, m["name"]))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def remove(lang, models_dir):
    path = os.path.join(models_dir, lang)
    if len(lang) != 2 or not lang.isalpha() or not os.path.isdir(path):
        raise RuntimeError("%r isn't installed" % lang)
    shutil.rmtree(path)
    print("Removed %s" % lang)


def main():
    if len(sys.argv) < 3:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    cmd = sys.argv[1]
    try:
        if cmd == "list":
            cat, d = catalogue(), sys.argv[2]
            for lang in sorted(cat):
                mark = "installed" if os.path.isdir(os.path.join(d, lang)) else "-"
                print("  %s  %-11s %3d MB  %s" % (lang, cat[lang]["name"], cat[lang]["size"] // 1000000, mark))
        elif cmd == "add" and len(sys.argv) == 4:
            add(sys.argv[2], sys.argv[3])
        elif cmd == "remove" and len(sys.argv) == 4:
            remove(sys.argv[2], sys.argv[3])
        else:
            print(__doc__.strip(), file=sys.stderr)
            return 2
    except Exception as e:      # one clear line for the user, not a traceback
        print("Error: %s" % e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
