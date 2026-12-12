"""Merge an arm64 and an x86_64 tree into one universal2 tree.

Usage: python3 packaging/fuse.py ARM64_DIR X86_64_DIR OUT_DIR
Prints the relative paths taken from the arm64 side where the text files differed.
"""
import filecmp
import fnmatch
import os
import shutil
import subprocess
import sys
from pathlib import Path

# Build-metadata files that legitimately differ between the two builds.
ALLOW_DIFFER = [
    "lib/python3.13/_sysconfigdata_*",
    "lib/python3.13/config-3.13-darwin/*",
    "lib/pkgconfig/*",
    "bin/python3*-config",
    "*.dist-info/RECORD",
    "*.dist-info/WHEEL",
    "*.dist-info/direct_url.json",
]
THIN = {b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe"}
FAT = {b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca"}


class FuseError(Exception):
    pass


def _entries(root: Path) -> set[str]:
    found = set()
    for dirpath, dirnames, filenames in os.walk(root):
        for name in dirnames + filenames:
            p = Path(dirpath, name)
            if p.is_symlink() or not p.is_dir():
                found.add(p.relative_to(root).as_posix())
    return found


def _is_macho(path: Path) -> bool:
    with open(path, "rb") as f:
        magic = f.read(4)
    return magic in THIN or magic in FAT


def _archs(path: Path) -> set[str]:
    return set(subprocess.check_output(["lipo", "-archs", str(path)]).decode().split())


def _combine(arm: Path, x86: Path, dst: Path, rel: str) -> None:
    if not (_is_macho(arm) and _is_macho(x86)):
        raise FuseError(f"{rel}: Mach-O on one side only")
    a, x = _archs(arm), _archs(x86)
    if len(a) == 1 and len(x) == 1 and a != x:
        subprocess.check_call(["lipo", "-create", str(arm), str(x86), "-output", str(dst)])
        shutil.copymode(arm, dst)
    elif {"arm64", "x86_64"} <= a:
        shutil.copy2(arm, dst)
    elif {"arm64", "x86_64"} <= x:
        shutil.copy2(x86, dst)
    else:
        raise FuseError(f"{rel}: cannot combine archs {sorted(a)} and {sorted(x)}")


def fuse(arm64: Path, x86_64: Path, out: Path) -> list[str]:
    if out.exists() and (not out.is_dir() or any(out.iterdir())):
        raise FuseError(f"{out} exists and is not an empty directory")
    arm_files, x86_files = _entries(arm64), _entries(x86_64)
    one_sided = sorted(arm_files ^ x86_files)
    if one_sided:
        raise FuseError(f"{one_sided[0]}: exists on one side only")

    out.mkdir(parents=True, exist_ok=True)
    taken = []
    for rel in sorted(arm_files):
        src_a, src_x, dst = arm64 / rel, x86_64 / rel, out / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        if src_a.is_symlink() or src_x.is_symlink():
            if not (src_a.is_symlink() and src_x.is_symlink() and os.readlink(src_a) == os.readlink(src_x)):
                raise FuseError(f"{rel}: symlink differs between trees")
            os.symlink(os.readlink(src_a), dst)
        elif filecmp.cmp(src_a, src_x, shallow=False):
            shutil.copy2(src_a, dst)
        elif _is_macho(src_a) or _is_macho(src_x):
            _combine(src_a, src_x, dst, rel)
        elif any(fnmatch.fnmatch(rel, pat) for pat in ALLOW_DIFFER):
            shutil.copy2(src_a, dst)
            taken.append(rel)
        else:
            raise FuseError(f"{rel}: differs between trees")
    return sorted(taken)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        print("usage: fuse.py ARM64_DIR X86_64_DIR OUT_DIR", file=sys.stderr)
        sys.exit(2)
    try:
        for rel in fuse(*(Path(p) for p in sys.argv[1:])):
            print(rel)
    except FuseError as e:
        print(f"fuse: {e}", file=sys.stderr)
        sys.exit(1)
