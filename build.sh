#!/usr/bin/env bash
# OpenWrt ImageBuilder for GL.iNet Flint 2 (GL-MT6000).
set -Eeuo pipefail
umask 022
export LC_ALL=C

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
resolve_version() {
  sed -nE 's/.*href="([0-9]{2}\.[0-9]{2}\.[0-9]+)\/".*/\1/p' |
    awk -v v="$1" 'v=="latest" || $0==v || index($0,v ".")==1' | sort -V | tail -1
}
if [[ ${1:-} == --self-test ]]; then
  listing=$(printf 'href="%s/"\n' 25.12.9 25.12.10 26.01.0 27.01.0-rc1)
  [[ $(resolve_version latest <<< "$listing") == 26.01.0 ]]
  [[ $(resolve_version 25.12 <<< "$listing") == 25.12.10 ]]
  [[ $(resolve_version 25.12.9 <<< "$listing") == 25.12.9 ]]
  [[ -z $(resolve_version 27.01 <<< "$listing") ]]
  exit 0
fi
default_branch=25.12
usage="Usage: ./build.sh [latest | MAJOR.MINOR | MAJOR.MINOR.PATCH] (default: $default_branch)"
(( $# <= 1 )) || die "$usage"
requested=${1:-$default_branch}
case $requested in -h|--help) echo "$usage"; exit 0 ;; esac
[[ $requested == latest || $requested =~ ^[0-9]{2}\.[0-9]{2}(\.[0-9]+)?$ ]] || die "$usage"
profile=glinet_gl-mt6000
target=mediatek/filogic
root=https://downloads.openwrt.org/releases
gpg_fpr=8A8BC12F46B836C0F9CDB36F1D53D1877742E911
nikki_key_sha=677ef1af372065e2e856175363e2da9471a6c5c6443563b912c8d325bfa1fbad
[[ $(uname -s):$(uname -m) == Linux:x86_64 ]] || die "Linux x86-64 is required"
(( EUID != 0 )) || die "run as a regular user without sudo"
declare -A packages=()
while read -r row || [[ -n $row ]]; do
  read -ra words <<< "${row%%#*}"
  for pkg in "${words[@]}"; do
    [[ $pkg =~ ^-?[a-zA-Z0-9][a-zA-Z0-9._+-]*$ ]] || die "invalid package: $pkg"
    name=${pkg#-}
    [[ ${packages[$name]:-$pkg} == "$pkg" ]] || die "conflicting entries for $name"
    packages[$name]=$pkg
  done
done < packages.txt
(( ${#packages[@]} )) || die "empty package list"
mapfile -t selection < <(printf '%s\n' "${packages[@]}" | sort)
# The APK tool in this ImageBuilder needs chown inside the target root.
# Map root to the calling UID for the build only; no host-root execution.
unshare --user --map-root-user true 2>/dev/null \
  || die "unprivileged user namespaces are unavailable; do not run the build with sudo"
fetch() { curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --connect-timeout 20 --retry 3 "$@"; }
echo '[1/6] Resolving OpenWrt release...'
version=$(fetch "$root/" | resolve_version "$requested")
[[ -n $version ]] || die "no stable release matches $requested"
branch=${version%.*}
feed=https://nikkinikki.pages.dev/openwrt-$branch/aarch64_cortex-a53/nikki/packages.adb
out=build
mkdir -p "$out"
work=$(mktemp -d)
publish=
trap 'rm -rf -- "$work"; if [[ -n $publish ]]; then rm -rf -- "$publish"; fi' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -m 700 "$work/gpg"
base=$root/$version/targets/$target
archive=openwrt-imagebuilder-$version-mediatek-filogic.Linux-x86_64.tar.zst
tarball=${IMAGEBUILDER_CACHE:-$work}/$archive
printf 'OpenWrt %s, profile %s\n' "$version" "$profile"

echo '[2/6] Verifying release signature...'
fetch -o "$work/sha256sums" "$base/sha256sums"
fetch -o "$work/sha256sums.asc" "$base/sha256sums.asc"
fetch -o "$work/openwrt.asc" https://raw.githubusercontent.com/openwrt/keyring/master/gpg/0x1D53D1877742E911.asc
gpg --batch --homedir "$work/gpg" --dearmor < "$work/openwrt.asc" > "$work/trusted.gpg"
gpg --batch --homedir "$work/gpg" --no-default-keyring --keyring "$work/trusted.gpg" \
    --status-fd 1 --verify "$work/sha256sums.asc" "$work/sha256sums" > "$work/gpg.status"
awk -v f="$gpg_fpr" '$2=="VALIDSIG" && $NF==f {ok=1} END{exit !ok}' "$work/gpg.status" \
  || die "sha256sums was not signed with the expected OpenWrt key"
digest=$(awk -v name="$archive" '{f=$2; sub(/^\*/, "", f); if (f==name) print $1}' "$work/sha256sums")
[[ $digest =~ ^[0-9a-f]{64}$ ]] || die "no valid ImageBuilder checksum in the signed list"
if [[ ${PREPARE_CACHE:-} == true ]]; then
  printf 'version=%s\ndigest=%s\narchive=%s\n' "$version" "$digest" "$archive" >> "$GITHUB_OUTPUT"
  exit 0
fi
ok_sha() { printf '%s  %s\n' "$1" "$2" | sha256sum --status -c; }
echo '[3/6] Preparing ImageBuilder...'
fetch -o /dev/null "$feed" || die "Nikki feed unavailable for OpenWrt $branch: $feed"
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
# Only public repository information; no router files, secrets or startup scripts.
files=$work/files
mkdir -p "$files/etc/apk/"{keys,repositories.d}
if [[ ${GITHUB_ACTIONS:-} == true ]]; then
  build_id=flint2-$version-$GITHUB_RUN_NUMBER-$GITHUB_RUN_ATTEMPT
  commit=${GITHUB_SHA:0:7}
else
  commit=$(git rev-parse --short HEAD 2>/dev/null || echo unknown)
  build_id=flint2-$version-local-$commit
fi
printf 'BUILD_ID=%s\nGIT_COMMIT=%s\n' "$build_id" "$commit" > "$files/etc/flint2-build"
install -m 644 "$work/nikki.pem" "$files/etc/apk/keys/nikki.pem"
printf '%s\n' "$feed" > "$files/etc/apk/repositories.d/nikki.list"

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
metadata=$work/metadata.json
"$builder/staging_dir/host/bin/fwtool" -i "$metadata" "$image"
python3 - "$metadata" "$version" "$profile" <<'PY'
import json, sys
p, release, profile = sys.argv[1:]
m = json.load(open(p))
v = m.get("version", {})
boards = set(m.get("supported_devices", []))
if (v.get("target") != "mediatek/filogic" or v.get("release", v.get("version")) != release
        or v.get("board") != profile or "glinet,gl-mt6000" not in boards):
    raise SystemExit(f"Unexpected firmware metadata: {m}")
PY
for pkg in "${selection[@]}" kernel; do
  if [[ $pkg == -* ]]; then
    if awk -v p="${pkg#-}" '$1==p {f=1} END{exit !f}' "$manifest"; then
      die "image contains excluded package: ${pkg#-}"
    fi
  else
    awk -v p="$pkg" '$1==p {f=1} END{exit !f}' "$manifest" || die "package missing from manifest: $pkg"
  fi
done
publish=$(mktemp -d "$out/.ready.XXXXXXXX")
cp -- "$image" "$publish/$build_id-sysupgrade.bin"
cp -- "$manifest" "$publish/$build_id.manifest"
cp -- "$metadata" "$publish/"
printf '%s\n' "${selection[@]}" > "$publish/packages.requested"
(cd "$publish"; sha256sum -- *.bin *.manifest metadata.json packages.requested > SHA256SUMS)
suffix=${publish##*.}
dest=$out/$version-$(date -u +%Y%m%dT%H%M%SZ)-$suffix
if [[ ${GITHUB_ACTIONS:-} == true ]]; then dest=$out/firmware; fi
mv -T -- "$publish" "$dest"
publish=
printf '\nBuild complete: %s\n' "$dest"
awk '$1 ~ /^(kernel|nikki|mihomo-meta|luci-app-nikki)$/ {print}' "$manifest"
printf 'Before flashing, verify your backup and test the image on the router with sysupgrade -T.\n'
