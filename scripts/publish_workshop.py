import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import tempfile
from urllib.request import Request, urlopen

from workshop_layout import APP_ID, ITEM_ID


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def current_main_revision() -> str:
    api = os.environ["GITHUB_API_URL"]
    repository = os.environ["GITHUB_REPOSITORY"]
    branch = os.environ.get("PZ_RELEASE_BRANCH", "main")
    request = Request(
        f"{api}/repos/{repository}/git/ref/heads/{branch}",
        headers={
            "Authorization": f"Bearer {os.environ['GH_TOKEN']}",
            "Accept": "application/vnd.github+json",
        },
    )
    with urlopen(request, timeout=20) as response:
        return json.load(response)["object"]["sha"]


def steam_config_paths() -> list[Path]:
    home = Path.home()
    return [
        home / "Steam" / "config" / "config.vdf",
        home / ".steam" / "steam" / "config" / "config.vdf",
        home / ".local" / "share" / "Steam" / "config" / "config.vdf",
    ]


def steam_workshop_log_paths() -> list[Path]:
    home = Path.home()
    return [
        home / "Steam" / "logs" / "workshop_log.txt",
        home / ".steam" / "steam" / "logs" / "workshop_log.txt",
        home / ".local" / "share" / "Steam" / "logs" / "workshop_log.txt",
    ]


def restore_steam_config(encoded_vdf: str) -> list[Path]:
    raw = base64.b64decode(encoded_vdf.strip(), validate=True)
    written: list[Path] = []
    seen_real: set[Path] = set()
    for target in steam_config_paths():
        target.parent.mkdir(parents=True, exist_ok=True)
        resolved = target.parent.resolve() / target.name
        if resolved in seen_real:
            continue
        seen_real.add(resolved)
        target.write_bytes(raw)
        try:
            os.chmod(target, stat.S_IRUSR | stat.S_IWUSR)
        except OSError:
            pass
        written.append(target)
    return written


def workshop_log_state(path: Path) -> tuple[int | None, int]:
    try:
        status = path.stat()
        return status.st_ino, status.st_size
    except FileNotFoundError:
        return None, 0


def workshop_upload_confirmed(path: Path, before: tuple[int | None, int]) -> bool:
    try:
        with path.open("rb") as stream:
            status = os.fstat(stream.fileno())
            if status.st_ino == before[0] and status.st_size >= before[1]:
                stream.seek(before[1])
            entries = stream.read().decode("utf-8", errors="replace")
    except FileNotFoundError:
        return False
    start = f"[AppID {APP_ID}] Upload starting for workshop item {ITEM_ID} by AppID {APP_ID}"
    finish = f"[AppID {APP_ID}] Upload finished for workshop item {ITEM_ID} : OK"
    _, marker, attempt = entries.rpartition(start)
    return bool(marker) and any(line.endswith(finish) for line in attempt.splitlines())


def commit_changenote(revision: str) -> str:
    repo_root = Path(__file__).resolve().parent.parent
    message = subprocess.check_output(
        ["git", "-C", str(repo_root), "show", "-s", "--format=%B", revision],
        encoding="utf-8",
    ).strip()
    # SteamCMD reads literal newlines in changenote; keep ASCII quotes out of the VDF value.
    message = re.sub(r"[\x00-\x08\x0b-\x1f\x7f]", "", message)
    message = re.sub(r'"([^"\n]*)"', r"«\1»", message).replace('"', "″")
    return "\n\n".join(filter(None, (message, f"Git {revision[:12]}")))


PREVIEW_MAX_BYTES = 1_024_000


def verify_artifact(artifact: Path, revision: str) -> tuple[Path, Path | None]:
    if not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise SystemExit("Invalid Git SHA")
    if (artifact / "revision.txt").read_text(encoding="ascii").strip() != revision:
        raise SystemExit("Artifact belongs to a different commit")

    content_dir = artifact / "content"
    if not content_dir.is_dir():
        raise SystemExit("Artifact is missing content/ directory")

    expected_lines = [
        line for line in (artifact / "SHA256SUMS").read_text(encoding="ascii").splitlines() if line.strip()
    ]
    actual_files = sorted(p.relative_to(content_dir).as_posix() for p in content_dir.rglob("*") if p.is_file())
    actual_lines = [f"{sha256(content_dir / rel)}  {rel}" for rel in actual_files]

    if not actual_lines or actual_lines != expected_lines:
        raise SystemExit("Artifact SHA-256 verification failed")

    preview_path = artifact / "preview.png"
    preview_sum = artifact / "PREVIEW_SHA256"
    if preview_path.is_file() or preview_sum.is_file():
        if not (preview_path.is_file() and preview_sum.is_file()):
            raise SystemExit("Incomplete preview artifact (preview.png / PREVIEW_SHA256)")
        if preview_path.stat().st_size > PREVIEW_MAX_BYTES:
            raise SystemExit("preview.png exceeds 1 MB Steam Workshop limit")
        expected_preview = preview_sum.read_text(encoding="ascii").strip()
        if expected_preview != f"{sha256(preview_path)}  preview.png":
            raise SystemExit("Preview SHA-256 verification failed")
        return content_dir, preview_path

    return content_dir, None


def publish(artifact: Path, revision: str) -> None:
    content_dir, preview_path = verify_artifact(artifact, revision)

    steam_username = os.environ.get("PZ_STEAM_USERNAME", "").strip()
    if not steam_username:
        raise SystemExit("PZ_STEAM_USERNAME environment variable is required")

    encoded_config = os.environ.get("STEAM_CONFIG_VDF", "").strip()
    restored_configs: list[Path] = []
    if encoded_config:
        restored_configs = restore_steam_config(encoded_config)

    try:
        with tempfile.TemporaryDirectory(prefix="pz-workshop-", dir=artifact.parent) as temporary:
            directory = Path(temporary)
            content_copy = directory / "content"
            shutil.copytree(content_dir, content_copy)

            preview_line = ""
            if preview_path is not None:
                preview_copy = directory / "preview.png"
                shutil.copyfile(preview_path, preview_copy)
                preview_line = f'    "previewfile" "{preview_copy}"\n'

            vdf = directory / "upload.vdf"
            vdf.write_text(
                f'''"workshopitem"
{{
    "appid" "{APP_ID}"
    "publishedfileid" "{ITEM_ID}"
    "contentfolder" "{content_copy}"
{preview_line}    "changenote" "{commit_changenote(revision)}"
}}
''',
                encoding="utf-8",
            )

            if current_main_revision() != revision:
                print("A newer commit already exists on main. Skipping stale publish.")
                return

            log_paths = steam_workshop_log_paths()
            before_states = {p: workshop_log_state(p) for p in log_paths}

            result = subprocess.run(
                ["steamcmd", "+login", steam_username, "+workshop_build_item", str(vdf), "+quit"],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                errors="replace",
                timeout=15 * 60,
            )

            reported_ids = re.findall(r"Published File ID:\s*(\d+)", result.stdout, flags=re.IGNORECASE)
            if reported_ids and any(item_id != ITEM_ID for item_id in reported_ids):
                raise SystemExit(f"SteamCMD reported unexpected PublishedFileID: {reported_ids}")

            console_ok = (
                result.returncode == 0
                and "ERROR!" not in result.stdout
                and bool(re.search(r"(?m)^\s*Success\.", result.stdout))
            )
            log_ok = any(workshop_upload_confirmed(p, before_states[p]) for p in log_paths)
            if not console_ok and not log_ok:
                tail = "\n".join(result.stdout.splitlines()[-40:])
                raise SystemExit(
                    "SteamCMD did not confirm the Workshop update. "
                    "If the cached Steam session expired, refresh the STEAM_CONFIG_VDF secret.\n"
                    f"--- steamcmd output (tail) ---\n{tail}"
                )
    finally:
        for cfg in restored_configs:
            try:
                cfg.unlink(missing_ok=True)
            except OSError:
                pass

    print(f"Updated Steam Workshop item {ITEM_ID} (AppID {APP_ID}), commit {revision}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("artifact", type=Path)
    parser.add_argument("revision")
    options = parser.parse_args()
    publish(options.artifact, options.revision)
