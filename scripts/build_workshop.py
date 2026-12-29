import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from workshop_layout import CONTENT_ROOTS, MOD_ID


ROOT = Path(__file__).resolve().parent.parent
PREVIEW_MAX_BYTES = 1_024_000


def build_preview(poster_path: Path, dst: Path) -> None:
    from PIL import Image

    with Image.open(poster_path) as src:
        rgb = src.convert("RGB")
        for size in ((512, 512), (256, 256)):
            resized = rgb.resize(size, Image.Resampling.LANCZOS)
            resized.save(dst, format="PNG", optimize=True)
            if dst.stat().st_size <= PREVIEW_MAX_BYTES:
                return
    raise SystemExit(
        f"Generated preview.png exceeds Steam limit ({dst.stat().st_size} > {PREVIEW_MAX_BYTES} bytes)"
    )


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def git_head(repo: Path) -> str:
    return subprocess.check_output(
        ["git", "-C", str(repo), "rev-parse", "HEAD"],
        encoding="utf-8",
    ).strip()


def find_luac() -> str | None:
    for candidate in ("luac5.1", "luac"):
        found = shutil.which(candidate)
        if found:
            return found
    return None


def validate_mod(repo: Path, require_luac: bool = False) -> str:
    mod_root = repo / "42"
    mod_info_path = mod_root / "mod.info"
    if not mod_info_path.is_file():
        raise SystemExit(f"Missing 42/mod.info: {mod_info_path}")

    info: dict[str, str] = {}
    for line in mod_info_path.read_text(encoding="utf-8").splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            info[k.strip()] = v.strip()

    if info.get("id") != MOD_ID:
        raise SystemExit(f"42/mod.info id must be {MOD_ID!r}, got {info.get('id')!r}")
    if not info.get("name"):
        raise SystemExit("42/mod.info missing name=")
    mod_version = info.get("modversion")
    if not mod_version:
        raise SystemExit("42/mod.info missing modversion=")

    shared_lua = mod_root / "media" / "lua" / "shared" / f"{MOD_ID}_Shared.lua"
    if shared_lua.is_file():
        shared_text = shared_lua.read_text(encoding="utf-8")
        m = re.search(r'TeamMap\.VERSION\s*=\s*"([^"]+)"', shared_text)
        if not m or m.group(1) != mod_version:
            found_ver = m.group(1) if m else None
            raise SystemExit(
                f"Version mismatch: 42/mod.info has modversion={mod_version}, "
                f"but {shared_lua.name} has TeamMap.VERSION={found_ver!r}"
            )

    lua_files = sorted(mod_root.rglob("*.lua"))
    if not lua_files:
        raise SystemExit("No .lua files found under 42/")

    luac = find_luac()
    if require_luac and not luac:
        raise SystemExit("luac5.1 / luac not found in PATH")

    for lua_file in lua_files:
        text = lua_file.read_text(encoding="utf-8")
        if "\u00b7" in text:
            raise SystemExit(f"Unsupported Cyrillic font char U+00B7 found in {lua_file.relative_to(repo)}")
        if luac:
            res = subprocess.run([luac, "-p", str(lua_file)], capture_output=True, text=True)
            if res.returncode != 0:
                raise SystemExit(f"Lua syntax error in {lua_file.relative_to(repo)}:\n{res.stderr or res.stdout}")

    json_files = sorted(mod_root.rglob("*.json"))
    for json_file in json_files:
        raw = json_file.read_text(encoding="utf-8")
        if "\u00b7" in raw:
            raise SystemExit(f"Unsupported Cyrillic font char U+00B7 found in {json_file.relative_to(repo)}")
        try:
            json.loads(raw)
        except json.JSONDecodeError as exc:
            raise SystemExit(f"Invalid JSON in {json_file.relative_to(repo)}: {exc}") from exc

    translate_root = mod_root / "media" / "lua" / "shared" / "Translate"
    en_sandbox: dict[str, str] = {}
    ru_sandbox: dict[str, str] = {}
    for fname in ("IG_UI.json", "Sandbox.json"):
        en_path = translate_root / "EN" / fname
        ru_path = translate_root / "RU" / fname
        if not en_path.is_file() or not ru_path.is_file():
            raise SystemExit(f"Missing EN or RU translation file: {fname}")
        en_data = json.loads(en_path.read_text(encoding="utf-8"))
        ru_data = json.loads(ru_path.read_text(encoding="utf-8"))
        en_keys = set(en_data.keys())
        ru_keys = set(ru_data.keys())
        if en_keys != ru_keys:
            missing_ru = sorted(en_keys - ru_keys)
            missing_en = sorted(ru_keys - en_keys)
            raise SystemExit(
                f"Translation key mismatch in {fname}: missing in RU={missing_ru}, missing in EN={missing_en}"
            )
        if fname == "Sandbox.json":
            en_sandbox = en_data
            ru_sandbox = ru_data

    sandbox_opts = mod_root / "media" / "sandbox-options.txt"
    if sandbox_opts.is_file():
        for line in sandbox_opts.read_text(encoding="utf-8").splitlines():
            m = re.match(r"^\s*option\s+([A-Za-z0-9_]+)\.([A-Za-z0-9_]+)", line)
            if m:
                prefix, opt_name = m.group(1), m.group(2)
                for key in (f"Sandbox_{prefix}_{opt_name}", f"Sandbox_{prefix}_{opt_name}_tooltip"):
                    if key not in en_sandbox or key not in ru_sandbox:
                        raise SystemExit(f"Missing Sandbox translation key: {key}")

    return mod_version


def collect_runtime_files(repo: Path) -> list[Path]:
    files: list[Path] = []
    for root_name in CONTENT_ROOTS:
        root_dir = repo / root_name
        if not root_dir.is_dir():
            continue
        for path in sorted(root_dir.rglob("*")):
            if not path.is_file():
                continue
            rel = path.relative_to(repo)
            if any(part.startswith(".") for part in rel.parts):
                continue
            files.append(rel)
    if not files:
        raise SystemExit("No runtime mod files found to package")
    return files


def build(output: Path, repo: Path = ROOT, require_luac: bool = False) -> None:
    mod_version = validate_mod(repo, require_luac=require_luac)
    revision = git_head(repo)
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists():
        raise SystemExit(f"Artifact directory already exists: {output}")

    runtime_files = collect_runtime_files(repo)

    with tempfile.TemporaryDirectory(dir=output.parent) as temporary:
        staging = Path(temporary)
        content_dir = staging / "content"
        mod_dst = content_dir / "mods" / MOD_ID
        checksum_lines: list[str] = []

        for rel in runtime_files:
            src = repo / rel
            dst = mod_dst / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, dst)
            rel_in_content = Path("mods", MOD_ID, rel).as_posix()
            checksum_lines.append(f"{sha256(dst)}  {rel_in_content}")

        checksum_lines.sort(key=lambda line: line.split("  ", 1)[1])

        poster_path = repo / "42" / "poster.png"
        preview_src: Path | None = None
        if poster_path.is_file():
            preview_src = staging / "preview.png"
            build_preview(poster_path, preview_src)

        output.mkdir()
        content_dir.rename(output / "content")
        (output / "SHA256SUMS").write_text("\n".join(checksum_lines) + "\n", encoding="ascii")
        if preview_src is not None:
            preview_dst = output / "preview.png"
            preview_src.rename(preview_dst)
            (output / "PREVIEW_SHA256").write_text(
                f"{sha256(preview_dst)}  preview.png\n", encoding="ascii"
            )
        (output / "revision.txt").write_text(f"{revision}\n", encoding="ascii")

    total_bytes = sum(p.stat().st_size for p in (output / "content").rglob("*") if p.is_file())
    preview_note = (
        f", preview.png {(output / 'preview.png').stat().st_size:,} bytes"
        if (output / "preview.png").is_file()
        else ""
    )
    print(
        f"Package verified: {MOD_ID} v{mod_version}, {len(runtime_files)} files, "
        f"{total_bytes:,} bytes{preview_note}, commit {revision}"
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("--require-luac", action="store_true")
    args = parser.parse_args()
    build(args.output, require_luac=args.require_luac)
