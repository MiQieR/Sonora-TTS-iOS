#!/usr/bin/env python3
"""Inspect Sonora/Resources/Info.plist and route build/notes for release or prerelease workflows."""

from __future__ import annotations

import argparse
import os
import plistlib
import re
import secrets
import subprocess
import sys
from pathlib import Path

INFO_PLIST = "Sonora/Resources/Info.plist"
LEGACY_INFO_PLISTS = (INFO_PLIST, "GeminiTTS/Resources/Info.plist")
ZERO_SHA = "0" * 40


def run_git(*args: str, check: bool = True) -> str:
    result = subprocess.run(
        ["git", *args],
        capture_output=True,
        text=True,
        check=check,
    )
    return result.stdout.strip()


def read_plist_bytes(data: bytes) -> tuple[str, str, str]:
    info = plistlib.loads(data)
    return (
        str(info["CFBundleShortVersionString"]),
        str(info["CFBundleVersion"]),
        str(info.get("CFBundleDisplayName", "Sonora")),
    )


def read_version_at(ref: str) -> str | None:
    for candidate in LEGACY_INFO_PLISTS:
        res = subprocess.run(
            ["git", "show", f"{ref}:{candidate}"],
            capture_output=True,
        )
        if res.returncode != 0:
            continue
        try:
            ver, _, _ = read_plist_bytes(res.stdout)
            return ver
        except Exception:
            continue
    return None


def is_prerelease_version(version: str) -> bool:
    lowered = version.lower()
    return "-" in version or any(token in lowered for token in ("rc", "beta", "alpha", "preview"))


def detect_push_base_ref(commit_sha: str, before_sha: str) -> str | None:
    base_ref = None
    if before_sha and before_sha != ZERO_SHA:
        check_before = subprocess.run(
            ["git", "cat-file", "-e", f"{before_sha}^{{commit}}"],
            capture_output=True,
        )
        if check_before.returncode == 0:
            base_ref = before_sha

    if base_ref is None:
        mb = subprocess.run(
            ["git", "merge-base", "HEAD", "origin/main"],
            capture_output=True,
            text=True,
        )
        if mb.returncode == 0 and mb.stdout.strip() and mb.stdout.strip() != commit_sha:
            base_ref = mb.stdout.strip()
        else:
            parent = subprocess.run(
                ["git", "rev-parse", "HEAD~1"],
                capture_output=True,
                text=True,
            )
            if parent.returncode == 0 and parent.stdout.strip():
                base_ref = parent.stdout.strip()

    if base_ref and read_version_at(base_ref) is None:
        parent = subprocess.run(
            ["git", "rev-parse", "HEAD~1"],
            capture_output=True,
            text=True,
        )
        if parent.returncode == 0 and parent.stdout.strip():
            base_ref = parent.stdout.strip()

    return base_ref


def generate_release_notes(
    *,
    tag: str,
    version: str,
    build_number: str,
    app_slug: str,
    is_prerelease: bool,
) -> str:
    tags_raw = run_git("tag", "--merged", "HEAD", "--sort=-v:refname", check=False)
    prev_tag = None
    for candidate in tags_raw.splitlines():
        candidate = candidate.strip()
        if not candidate or candidate == tag:
            continue
        if re.match(r"^v\d+\.\d+", candidate):
            if not is_prerelease and is_prerelease_version(candidate):
                continue
            prev_tag = candidate
            break

    log_range = f"{prev_tag}..HEAD" if prev_tag else "HEAD"
    subjects = run_git("log", "--no-merges", "--pretty=format:%s", log_range, check=False).splitlines()

    added: list[str] = []
    fixed: list[str] = []
    improved: list[str] = []
    cc_pattern = re.compile(r"^(?P<type>[a-zA-Z]+)(?:\((?P<scope>[^)]*)\))?!?:\s*(?P<desc>.+)$")

    for subj in subjects:
        subj = subj.strip()
        if not subj or subj == "Initial commit":
            continue
        match = cc_pattern.match(subj)
        if match:
            ctype = match.group("type").lower()
            scope = (match.group("scope") or "").lower()
            desc = match.group("desc").strip()
            if ctype == "ci" or scope == "ci":
                continue
            if ctype in ("feat", "add"):
                added.append(desc)
            elif ctype == "fix":
                fixed.append(desc)
            elif ctype in ("style", "refactor", "perf", "docs", "test"):
                improved.append(desc)
            elif ctype == "chore":
                if not any(skip in desc for skip in ("升级版本", "合并远程仓库", "同步", ".gitignore")):
                    improved.append(desc)
        else:
            improved.append(subj)

    lines: list[str] = []
    if is_prerelease:
        lines.append(
            f"> ⚠️ **Preview 预览版本**：本版本为测试预览版（`{version}`，Build `{build_number}`），供提前体验与反馈。"
        )
        lines.append("")

    lines.append(f"## 更新内容（{tag} · Build {build_number}）")
    lines.append("")

    if added:
        lines.append("### ✨ 新增 (Add)")
        for item in added:
            lines.append(f"- {item}")
        lines.append("")
    if fixed:
        lines.append("### 🐛 修复 (Fix)")
        for item in fixed:
            lines.append(f"- {item}")
        lines.append("")
    if improved:
        lines.append("### 🛠 优化与调整 (Improve)")
        for item in improved:
            lines.append(f"- {item}")
        lines.append("")
    if not (added or fixed or improved):
        lines.append(f"- 版本号更新至 `{version}`（Build `{build_number}`）。")
        lines.append("")

    lines.append("### 📦 安装说明")
    lines.append(f"- 附件为 **未签名（Unsigned）arm64 Release IPA**：`{app_slug}-{tag}-unsigned.ipa`。")
    lines.append("- 支持通过 TrollStore、AltStore、SideStore、Sideloadly 等工具自签名或直接安装至 iOS 17.0+ 设备。")
    return "\n".join(lines)


def write_github_outputs(outputs: dict[str, str]) -> None:
    out_file = os.environ.get("GITHUB_OUTPUT")
    if not out_file:
        for k, v in outputs.items():
            if k != "release_notes":
                print(f"{k}={v}")
        return
    with open(out_file, "a", encoding="utf-8") as f:
        for name, value in outputs.items():
            delim = f"EOF_{secrets.token_hex(8)}"
            f.write(f"{name}<<{delim}\n{value}\n{delim}\n")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--channel", choices=("release", "prerelease"), required=True)
    args = parser.parse_args(argv)

    commit_sha = run_git("rev-parse", "HEAD")
    version, build_number, display_name = read_plist_bytes(Path(INFO_PLIST).read_bytes())
    app_slug = re.sub(r"\s+", "", display_name) or "Sonora"

    version_is_prerelease = is_prerelease_version(version)
    channel_is_prerelease = args.channel == "prerelease"
    event_name = os.environ.get("EVENT_NAME", "")

    should_build = True
    if event_name == "push":
        base_ref = detect_push_base_ref(commit_sha, os.environ.get("BEFORE_SHA", ""))
        prev_version = read_version_at(base_ref) if base_ref else None
        print(f"Detected push version check: prev={prev_version!r} -> curr={version!r} (base={base_ref})")
        if prev_version == version:
            should_build = False
            print("Version unchanged; skipping IPA build.")
        elif channel_is_prerelease != version_is_prerelease:
            should_build = False
            expected = "prerelease-ipa.yml" if version_is_prerelease else "release-ipa.yml"
            print(f"Version {version!r} belongs to {expected}; skipping {args.channel} workflow.")

    tag = os.environ.get("INPUT_TAG", "").strip() or f"v{version}"
    is_prerelease = channel_is_prerelease
    input_latest = os.environ.get("INPUT_LATEST", "auto").strip() or "auto"
    if is_prerelease:
        is_latest = False
    elif input_latest == "false":
        is_latest = False
    else:
        is_latest = True

    title = f"{display_name} {tag} (Preview)" if is_prerelease else f"{display_name} {tag}"
    custom_notes = os.environ.get("INPUT_NOTES", "").strip()
    notes_body = (
        custom_notes
        if custom_notes
        else generate_release_notes(
            tag=tag,
            version=version,
            build_number=build_number,
            app_slug=app_slug,
            is_prerelease=is_prerelease,
        )
    )

    write_github_outputs(
        {
            "should_build": "true" if should_build else "false",
            "commit_sha": commit_sha,
            "version": version,
            "build_number": build_number,
            "tag": tag,
            "title": title,
            "app_slug": app_slug,
            "is_prerelease": "true" if is_prerelease else "false",
            "is_latest": "true" if is_latest else "false",
            "release_notes": notes_body,
        }
    )

    print(
        f"channel={args.channel}, should_build={should_build}, app={display_name} ({app_slug}), "
        f"tag={tag}, version={version}, build={build_number}, prerelease={is_prerelease}, latest={is_latest}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
