#!/usr/bin/env bash
set -euo pipefail

ACTION="${1:-package}"
IPA_NAME="${APP_SLUG}-${TAG}-unsigned.ipa"
IPA_PATH="dist/${IPA_NAME}"

case "$ACTION" in
  package)
    SRC_IPA="dist/Sonora-unsigned.ipa"
    if [ ! -f "$SRC_IPA" ]; then
      echo "ERROR: Built unsigned IPA not found at $SRC_IPA" >&2
      ls -la dist/ || true
      exit 1
    fi

    cp "$SRC_IPA" "$IPA_PATH"
    SHA256="$(shasum -a 256 "$IPA_PATH" | awk '{print $1}')"
    SIZE="$(ls -lh "$IPA_PATH" | awk '{print $5}')"

    export IPA_NAME IPA_PATH SHA256 SIZE
    python3 - <<'PY'
import os
import plistlib
import zipfile
from pathlib import Path

ipa_path = Path(os.environ["IPA_PATH"])
with zipfile.ZipFile(ipa_path) as zf:
    info = plistlib.loads(zf.read("Payload/Sonora.app/Info.plist"))

built_ver = info.get("CFBundleShortVersionString")
built_build = info.get("CFBundleVersion")
print(f"Verified IPA Info.plist: CFBundleShortVersionString={built_ver!r}, CFBundleVersion={built_build!r}")

expected_ver = os.environ.get("EXPECTED_VERSION", "").strip()
if expected_ver and built_ver != expected_ver:
    raise SystemExit(f"ERROR: Built IPA version {built_ver!r} != expected {expected_ver!r}")

notes = os.environ["RELEASE_NOTES"].rstrip()
ipa_name = os.environ["IPA_NAME"]
sha256 = os.environ["SHA256"]
size = os.environ["SIZE"]

checksum_block = (
    f"\n\n### 🔐 文件校验\n"
    f"- 文件名：`{ipa_name}`（{size}）\n"
    f"- SHA-256：`{sha256}`\n"
)
Path("release_notes.md").write_text(notes + checksum_block, encoding="utf-8")
PY

    if [ -n "${GITHUB_OUTPUT:-}" ]; then
      echo "ipa_name=${IPA_NAME}" >> "$GITHUB_OUTPUT"
      echo "ipa_path=${IPA_PATH}" >> "$GITHUB_OUTPUT"
    fi
    ;;

  publish)
    if [ ! -f "$IPA_PATH" ] || [ ! -f "release_notes.md" ]; then
      echo "ERROR: Missing packaged IPA ($IPA_PATH) or release_notes.md" >&2
      exit 1
    fi

    if gh release view "$TAG" >/dev/null 2>&1; then
      echo "Release ${TAG} already exists; updating notes and asset..."
      EDIT_ARGS=(--title "$TITLE" --notes-file release_notes.md)
      if [ "$IS_PRERELEASE" = "true" ]; then
        EDIT_ARGS+=(--prerelease)
      else
        EDIT_ARGS+=(--prerelease=false)
        if [ "$IS_LATEST" = "true" ]; then
          EDIT_ARGS+=(--latest)
        else
          EDIT_ARGS+=(--latest=false)
        fi
      fi
      gh release edit "$TAG" "${EDIT_ARGS[@]}"
      gh release upload "$TAG" "$IPA_PATH" --clobber
    else
      echo "Creating new Release ${TAG}..."
      CREATE_ARGS=(--title "$TITLE" --notes-file release_notes.md)
      if [ -z "$(git ls-remote --tags origin "refs/tags/${TAG}")" ]; then
        CREATE_ARGS+=(--target "$COMMIT_SHA")
      fi
      if [ "$IS_PRERELEASE" = "true" ]; then
        CREATE_ARGS+=(--prerelease)
      else
        if [ "$IS_LATEST" = "true" ]; then
          CREATE_ARGS+=(--latest)
        else
          CREATE_ARGS+=(--latest=false)
        fi
      fi
      gh release create "$TAG" "$IPA_PATH" "${CREATE_ARGS[@]}"
    fi
    ;;

  *)
    echo "Usage: $0 {package|publish}" >&2
    exit 1
    ;;
esac
