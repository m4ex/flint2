#!/usr/bin/env bash
# OpenWrt ImageBuilder for GL.iNet Flint 2 (GL-MT6000).
set -Eeuo pipefail
umask 022
export LC_ALL=C

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

source ./openwrt.sh

if [[ ${1:-} == --self-test ]]; then
  listing=$(printf 'href="%s/"\n' 25.12.9 25.12.10 26.01.0 27.01.0-rc1)
  [[ $(resolve_version latest <<< "$listing") == 26.01.0 ]]
  [[ $(resolve_version 25.12 <<< "$listing") == 25.12.10 ]]
  [[ $(resolve_version 25.12.9 <<< "$listing") == 25.12.9 ]]
  [[ -z $(resolve_version 27.01 <<< "$listing") ]]
  exit 0
fi

# Validate the release selector before accessing the network.
usage="Usage: ./build.sh [latest | MAJOR.MINOR | MAJOR.MINOR.PATCH] (default: $OPENWRT_BRANCH)"
(( $# <= 1 )) || die "$usage"
requested=${1:-$OPENWRT_BRANCH}
case $requested in -h|--help) echo "$usage"; exit 0 ;; esac
[[ $requested == latest || $requested =~ ^[0-9]{2}\.[0-9]{2}(\.[0-9]+)?$ ]] || die "$usage"

profile=glinet_gl-mt6000
nikki_key_sha=677ef1af372065e2e856175363e2da9471a6c5c6443563b912c8d325bfa1fbad

[[ $(uname -s):$(uname -m) == Linux:x86_64 ]] || die "Linux x86-64 is required"
(( EUID != 0 )) || die "run as a regular user without sudo"

# The full image extends the base package list.
declare -A packages=()
variant=${VARIANT:-base}
lists=(packages.txt)
case $variant in
  base) ;;
  full) lists+=(packages-full.txt) ;;
  *) die 'VARIANT must be base or full' ;;
esac

# Deduplicate requests and reject conflicting inclusions and exclusions.
for list in "${lists[@]}"; do
  while read -r row || [[ -n $row ]]; do
    read -ra words <<< "${row%%#*}"
    for pkg in "${words[@]}"; do
      [[ $pkg =~ ^-?[a-zA-Z0-9][a-zA-Z0-9._+-]*$ ]] || die "invalid package: $pkg"
      name=${pkg#-}
      [[ ${packages[$name]:-$pkg} == "$pkg" ]] || die "conflicting entries for $name"
      packages[$name]=$pkg
    done
  done < "$list"
done

(( ${#packages[@]} )) || die "empty package list"
mapfile -t selection < <(printf '%s\n' "${packages[@]}" | sort)

# The APK tool in this ImageBuilder needs chown inside the target root.
# Map root to the calling UID for the build only; no host-root execution.
unshare --user --map-root-user true 2>/dev/null \
  || die "unprivileged user namespaces are unavailable; do not run the build with sudo"

echo '[1/6] Resolving OpenWrt release...'
version=$(openwrt_version "$requested")
branch=${version%.*}
feed=https://nikkinikki.pages.dev/openwrt-$branch/$OPENWRT_ARCH/nikki/packages.adb

# Clean up temporary files and incomplete output on failure.
out=build
mkdir -p "$out"
work=$(mktemp -d)
publish=
trap 'rm -rf -- "$work"; if [[ -n $publish ]]; then rm -rf -- "$publish"; fi' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

base=$OPENWRT_RELEASES/$version/targets/$OPENWRT_TARGET
archive=openwrt-imagebuilder-$version-${OPENWRT_TARGET//\//-}.Linux-x86_64.tar.zst
tarball=${IMAGEBUILDER_CACHE:-$work}/$archive
printf 'OpenWrt %s, profile %s\n' "$version" "$profile"

echo '[2/6] Verifying release signature...'
verify_release "$base" "$work"
digest=$(awk -v name="$archive" '{f=$2; sub(/^\*/, "", f); if (f==name) print $1}' "$work/sha256sums")
[[ $digest =~ ^[0-9a-f]{64}$ ]] || die "no valid ImageBuilder checksum in the signed list"

# Actions needs the signed digest before restoring the ImageBuilder cache.
if [[ ${PREPARE_CACHE:-} == true ]]; then
  printf 'version=%s\ndigest=%s\narchive=%s\n' "$version" "$digest" "$archive" >> "$GITHUB_OUTPUT"
  exit 0
fi

ok_sha() { printf '%s  %s\n' "$1" "$2" | sha256sum --status -c; }

echo '[3/6] Preparing ImageBuilder...'
fetch -o /dev/null "$feed" || die "Nikki feed unavailable for OpenWrt $branch: $feed"

# Apply the same checksum check to cached and fresh downloads.
if [[ -f $tarball ]] && ok_sha "$digest" "$tarball"; then
  echo 'Verified cached ImageBuilder archive.'
else
  echo "Downloading $archive..."
  fetch -o "$work/download" "$base/$archive"
  ok_sha "$digest" "$work/download" || die "ImageBuilder checksum mismatch"
  mkdir -p "${tarball%/*}"
  mv -fT "$work/download" "$tarball"
fi

tar --zstd -xf "$tarball" -C "$work"
builder=$work/${archive%.tar.zst}
[[ -f $builder/Makefile && -f $builder/repositories ]] || die "unexpected ImageBuilder archive layout"

echo '[4/6] Configuring Nikki repository...'
mkdir -p "$builder/tmp" "$work/images"
fetch -o "$work/nikki.pem" https://nikkinikki.pages.dev/public-key.pem
ok_sha "$nikki_key_sha" "$work/nikki.pem" || die "Nikki signing key changed; verify the new key with the maintainer first"
install -m 644 "$work/nikki.pem" "$builder/keys/nikki.pem"
printf '\n%s\n' "$feed" >> "$builder/repositories"

# The overlay carries the build identity and public repository settings.
files=$work/files
mkdir -p "$files/etc/apk/"{keys,repositories.d}

if [[ ${GITHUB_ACTIONS:-} == true ]]; then
  build_id=flint2-$version-$GITHUB_RUN_NUMBER-$GITHUB_RUN_ATTEMPT
  commit=${GITHUB_SHA:0:7}
else
  commit=$(git rev-parse --short HEAD 2>/dev/null || echo unknown)
  build_id=flint2-$version-local-$commit
fi
build_id=$build_id-$variant
printf 'BUILD_ID=%s\nGIT_COMMIT=%s\n' "$build_id" "$commit" > "$files/etc/flint2-build"

install -m 644 "$work/nikki.pem" "$files/etc/apk/keys/nikki.pem"
printf '%s\n' "$feed" > "$files/etc/apk/repositories.d/nikki.list"

# Both ImageBuilder and the running router need the same trusted feed.
if [[ $variant == full ]]; then
  [[ ${APK_KEY_SHA256:-} =~ ^[0-9a-f]{64}$ ]] || die 'Set APK_KEY_SHA256 for full'
  index=$APK_REPOSITORY/$(apk_path "$branch")/packages.adb

  fetch -o "$work/flint2.pem" "$APK_REPOSITORY/public-key.pem"
  ok_sha "$APK_KEY_SHA256" "$work/flint2.pem" || die 'Unexpected Flint 2 signing key'
  fetch -o /dev/null "$index" || die "Missing Flint 2 feed for $branch"

  install -m 644 "$work/flint2.pem" "$builder/keys/flint2.pem"
  install -m 644 "$work/flint2.pem" "$files/etc/apk/keys/flint2.pem"
  printf '%s\n' "$index" >> "$builder/repositories"
  printf '%s\n' "$index" > "$files/etc/apk/repositories.d/flint2.list"
fi

echo '[5/6] Building firmware...'
if [[ ${GITHUB_ACTIONS:-} == true ]]; then echo '::group::ImageBuilder output'; fi
unshare --user --map-root-user make -C "$builder" image PROFILE="$profile" PACKAGES="${selection[*]}" \
  ROOTFS_FILESYSTEM=squashfs FILES="$files" BIN_DIR="$work/images"
if [[ ${GITHUB_ACTIONS:-} == true ]]; then echo '::endgroup::'; fi

echo '[6/6] Verifying firmware and package manifest...'
shopt -s nullglob
images=("$work/images/"*"$profile"-squashfs-sysupgrade.bin)
manifests=("$work/images/"*"$profile".manifest)
(( ${#images[@]} == 1 && ${#manifests[@]} == 1 )) || die "expected exactly one Flint 2 sysupgrade image and one manifest"
image=${images[0]}
manifest=${manifests[0]}

# Check the embedded device and release information, not just the filename.
metadata=$work/metadata.json
"$builder/staging_dir/host/bin/fwtool" -i "$metadata" "$image"
python3 - "$metadata" "$version" "$profile" "$OPENWRT_TARGET" <<'PY'
import json, sys
p, release, profile, target = sys.argv[1:]
m = json.load(open(p))
v = m.get("version", {})
boards = set(m.get("supported_devices", []))
if (v.get("target") != target or v.get("release", v.get("version")) != release
        or v.get("board") != profile or "glinet,gl-mt6000" not in boards):
    raise SystemExit(f"Unexpected firmware metadata: {m}")
PY

# Compare the resolved manifest with explicit package requests.
for pkg in "${selection[@]}" kernel; do
  if [[ $pkg == -* ]]; then
    if awk -v p="${pkg#-}" '$1==p {f=1} END{exit !f}' "$manifest"; then
      die "image contains excluded package: ${pkg#-}"
    fi
  else
    awk -v p="$pkg" '$1==p {f=1} END{exit !f}' "$manifest" || die "package missing from manifest: $pkg"
  fi
done

# Stage the complete artifact set before exposing it under its final name.
publish=$(mktemp -d "$out/.ready.XXXXXXXX")
cp -- "$image" "$publish/$build_id-sysupgrade.bin"
cp -- "$manifest" "$publish/$build_id.manifest"
cp -- "$metadata" "$publish/"
printf '%s\n' "${selection[@]}" > "$publish/packages.requested"
(cd "$publish"; sha256sum -- *.bin *.manifest metadata.json packages.requested > SHA256SUMS)

suffix=${publish##*.}
dest=$out/$version-$(date -u +%Y%m%dT%H%M%SZ)-$suffix
if [[ ${GITHUB_ACTIONS:-} == true ]]; then dest=$out/$variant; fi
mv -T -- "$publish" "$dest"
publish=

printf '\nBuild complete: %s\n' "$dest"
awk '$1 ~ /^(kernel|nikki|mihomo-meta|luci-app-nikki)$/ {print}' "$manifest"
printf 'Before flashing, verify your backup and test the image on the router with sysupgrade -T.\n'
