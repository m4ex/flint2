#!/usr/bin/env bash
set -Eeuo pipefail
export LC_ALL=C
source ./openwrt.sh

path=$(apk_path "$OPENWRT_BRANCH")
site=$PWD/build/pages
repo=$site/$path

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

if [[ ${1:-} == build ]]; then
  # Select the SDK from the signed release checksums.
  version=$(openwrt_version "$OPENWRT_BRANCH")
  base=$OPENWRT_RELEASES/$version/targets/$OPENWRT_TARGET
  printf 'OpenWrt SDK %s, target %s\n' "$version" "$OPENWRT_TARGET"
  verify_release "$base" "$work"
  cd "$work"
  mapfile -t archives < <(
    awk '{sub(/^\*/,"",$2); print $2}' sha256sums |
      grep -E "^openwrt-sdk-[0-9.]+-${OPENWRT_TARGET//\//-}_[-a-zA-Z0-9._]+\.Linux-x86_64\.tar\.zst$"
  )
  [[ ${#archives[@]} == 1 && ${archives[0]} == openwrt-sdk-"$version"-* ]]

  # Verify the archive before extracting any build tools.
  archive=${archives[0]}
  fetch -o "$archive" "$base/$archive"
  awk -v a="$archive" '$2==a || $2=="*"a' sha256sums | sha256sum -c -
  tar --zstd -xf "$archive"
  cd - >/dev/null

  # The package recipe installs the upstream ARM64 binary without compiling Go.
  sdk=$work/${archive%.tar.zst}
  cp -R packages/vmagent "$sdk/package/"
  echo CONFIG_PACKAGE_vmagent=m > "$sdk/.config"
  make -C "$sdk" defconfig
  make -C "$sdk" package/vmagent/compile V=s

  # OpenWrt bundles apk as a launcher next to the hidden executable.
  mkdir -p build/host/bin
  cp "$sdk/staging_dir/host/bin/"{apk,.apk.bin} build/host/bin/
  cp -a "$sdk/staging_dir/host/lib" build/host/
  build/host/bin/apk --version

  # Only vmagent goes to the signing step, not the SDK's runtime packages.
  mapfile -t built < <(find "$sdk/bin" -type f -name 'vmagent-*.apk')
  [[ ${#built[@]} == 1 ]]
  cp "${built[0]}" build/
  sha256sum "build/${built[0]##*/}" > build/unsigned.sha256
  exit 0
fi

[[ ${1:-} == sign ]]
mkdir -p "$repo" "$work/keys"

# Test runs use a disposable key and exercise the same signing commands.
key=$work/private.pem
if [[ ${PUBLISH:-false} == true ]]; then
  (umask 077; printf '%s\n' "${APK_SIGNING_KEY:?Missing signing key}" > "$key")
  unset APK_SIGNING_KEY
else
  openssl genrsa -out "$key" 3072
fi

# Check the published key against the fingerprint used by ImageBuilder.
openssl pkey -in "$key" -pubout -out "$site/public-key.pem"
if [[ ${PUBLISH:-false} == true ]]; then
  [[ ${APK_KEY_SHA256:-} =~ ^[0-9a-f]{64}$ ]]
  echo "$APK_KEY_SHA256  $site/public-key.pem" | sha256sum -c -
fi
cp "$site/public-key.pem" "$work/keys/flint2.pem"

# Only accept the unsigned SDK output from the preceding build step.
apk=$PWD/build/host/bin/apk
packages=(build/vmagent-*.apk)
[[ ${#packages[@]} == 1 && -f ${packages[0]} ]]
sha256sum "${packages[0]}" | cmp - build/unsigned.sha256
cp "${packages[0]}" "$repo/"
cd "$repo"
pkg=${packages[0]##*/}

# mkpkg emits no signature. Permit unsigned input only for the initial signing.
"$apk" adbsign --allow-untrusted --sign "$key" "$pkg"

# Verify the signature and compare the packaged binary with the upstream digest.
trusted=(--keys-dir "$work/keys")
"$apk" verify "${trusted[@]}" "$pkg"
mkdir "$work/root"
"$apk" extract "${trusted[@]}" --destination "$work/root" "$pkg"
bin=$work/root/usr/bin/vmagent
echo "ac6a052c9c3ebba50a61cf76df26945b09a5e394a728870f2834f56fea138cca  $bin" | sha256sum -c -
file "$bin" | grep 'ARM aarch64.*statically linked'

# Run the ARM64 binary under QEMU to check its version and scrape configuration.
qemu-aarch64 "$bin" -version 2>&1 | grep -F "$(sed -E 's/^vmagent-(.*)-r[0-9]+.apk$/\1/' <<< "$pkg")"
qemu-aarch64 "$bin" \
  -promscrape.config="$work/root/etc/vmagent/scrape.yaml" \
  -promscrape.config.dryRun \
  -remoteWrite.url=http://127.0.0.1/api/v1/write

# Keep the last signed APK for clients with a cached index.
if [[ ${PUBLISH:-false} == true ]]; then
  url=$APK_REPOSITORY/$path
  status=$(curl -sS --max-time 30 --retry 3 -o "$work/latest" -w '%{http_code}' "$url/latest")
  if [[ $status == 200 ]]; then
    old=$(cat "$work/latest")
    [[ $old =~ ^vmagent-[0-9.]+-r[0-9]+\.apk$ && $old != "$pkg" ]] || { echo 'Bump PKG_RELEASE before publishing'; exit 1; }
    fetch -o "$old" "$url/$old"
    "$apk" verify "${trusted[@]}" "$old"
  else
    [[ $status == 404 ]]
  fi
fi

# Index both revisions and record the current one for the next deployment.
echo "$pkg" > latest
"$apk" mkndx "${trusted[@]}" --sign "$key" --output packages.adb ./*.apk

# Confirm a client using only this repository fetches the new package.
mkdir "$work/check"
"$apk" fetch "${trusted[@]}" --arch "$OPENWRT_ARCH" --no-cache \
  --repositories-file /dev/null --repository "file://$repo/packages.adb" \
  --output "$work/check" vmagent
cmp "$pkg" "$work/check/$pkg"
