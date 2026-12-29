#!/usr/bin/env bash
set -Eeuo pipefail
export LC_ALL=C
source ./openwrt.sh

path=$(apk_path "$OPENWRT_BRANCH")
site=$PWD/build/pages
repo=$site/$path
names=(vmagent mihomo-exporter prometheus-node-exporter-lua-nlbwmon prometheus-snmp-exporter prometheus-blackbox-exporter)
src=$PWD/packages

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

if [[ ${1:-} == build || ${1:-} == tools ]]; then
  # Select the SDK from the signed release checksums.
  if [[ $1 == build ]]; then
    version=$(openwrt_version "$OPENWRT_BRANCH")
    mkdir -p build
    echo "$version" > build/sdk-version
  else
    # Never run host executables supplied by a CI artifact when signing.
    version=$(<build/sdk-version)
    [[ $version =~ ^[0-9]{2}\.[0-9]{2}\.[0-9]+$ && ${version%.*} == "$OPENWRT_BRANCH" ]]
  fi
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

  sdk=$work/${archive%.tar.zst}
  # OpenWrt bundles apk as a launcher next to the hidden executable.
  mkdir -p build/host/bin
  cp "$sdk/staging_dir/host/bin/"{apk,.apk.bin} build/host/bin/
  cp -a "$sdk/staging_dir/host/lib" build/host/
  build/host/bin/apk --version
  if [[ $1 == tools ]]; then
    exit 0
  fi

  # Install the upstream ARM64 binaries without compiling Go.
  cp -R "${names[@]/#/packages/}" "$sdk/package/"
  printf 'CONFIG_PACKAGE_%s=m\n' "${names[@]}" > "$sdk/.config"
  make -C "$sdk" defconfig
  for name in "${names[@]}"; do
    make -C "$sdk" "package/$name/compile" V=s
  done
  for name in "${names[@]}"; do
    mapfile -t built < <(find "$sdk/bin" -type f -name "$name-*.apk")
    [[ ${#built[@]} == 1 ]]
    cp "${built[0]}" build/
    sha256sum "build/${built[0]##*/}"
  done > build/unsigned.sha256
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
packages=()
for name in "${names[@]}"; do
  packages+=(build/"$name"-*.apk)
done
[[ ${#packages[@]} == ${#names[@]} ]]
sha256sum "${packages[@]}" | cmp - build/unsigned.sha256
cp "${packages[@]}" "$repo/"
cd "$repo"
trusted=(--keys-dir "$work/keys")
packages=("${packages[@]##*/}")
for i in "${!names[@]}"; do
  name=${names[i]}
  pkg=${packages[i]}
  [[ $pkg =~ ^$name-([0-9.]+)-r[0-9]+\.apk$ ]]
  version=${BASH_REMATCH[1]}
  "$apk" adbsign --allow-untrusted --sign "$key" "$pkg"
  "$apk" verify "${trusted[@]}" "$pkg"
  mkdir "$work/$name"
  "$apk" extract "${trusted[@]}" --destination "$work/$name" "$pkg"
  bin=$work/$name/usr/bin/$name
  case $name in
    prometheus-blackbox-exporter) digest=b98fc66133a29ae9bd1bda87ed198bf65fc22204bc22076ab564a1d9a01cf61e ;;
    prometheus-node-exporter-lua-nlbwmon)
      cmp "$src/$name/files/nlbwmon.lua" "$work/$name/usr/lib/lua/prometheus-collectors/nlbwmon.lua"
      continue ;;
    prometheus-snmp-exporter) digest=4d937cdbdd766a398b9402e1427d348a5c1b5e2200a78bcb751a7a5e4e913696 ;;
    vmagent) digest=ac6a052c9c3ebba50a61cf76df26945b09a5e394a728870f2834f56fea138cca ;;
    mihomo-exporter) digest=b1c636d8cc5c240b7cc022b70f75654efb1db55125ed682cb500c0dea391fa64 ;;
  esac
  echo "$digest  $bin" | sha256sum -c -
  file "$bin" | grep 'ARM aarch64.*statically linked'
  qemu-aarch64 "$bin" --version 2>&1 | grep -F "$version"
done

bb=$work/prometheus-blackbox-exporter
config=$bb/etc/prometheus-blackbox-exporter/blackbox.yml
cmp "$src/prometheus-blackbox-exporter/files/blackbox.yml" "$config"
bash "$src/../tests/blackbox.sh" "$config" qemu-aarch64 "$bb/usr/bin/prometheus-blackbox-exporter"
qemu-aarch64 "$work/vmagent/usr/bin/vmagent" \
  -promscrape.config="$src/../docs/blackbox-vmagent.yaml" \
  -promscrape.config.dryRun -remoteWrite.url=http://127.0.0.1/api/v1/write

snmp=$work/prometheus-snmp-exporter
conf=$snmp/etc/prometheus-snmp-exporter
cmp "$src/prometheus-snmp-exporter/files/auth.yml" "$conf/auth.yml"
qemu-aarch64 "$snmp/usr/bin/prometheus-snmp-exporter" --dry-run \
  --config.file="$conf/snmp.yml" --config.file="$conf/auth.yml"

# Validate the optional Synology jobs alongside the default jobs.
sed 's/^#  /  /' "$work/vmagent/etc/vmagent/scrape.yaml" > "$work/scrape.yaml"
qemu-aarch64 "$work/vmagent/usr/bin/vmagent" \
  -promscrape.config="$work/scrape.yaml" \
  -promscrape.config.dryRun \
  -remoteWrite.url=http://127.0.0.1/api/v1/write

# Keep the last signed APK for clients with a cached index.
if [[ ${PUBLISH:-false} == true ]]; then
  url=$APK_REPOSITORY/$path
  status=$(curl -sS --max-time 30 --retry 3 -o "$work/latest" -w '%{http_code}' "$url/latest")
  if [[ $status == 200 ]]; then
    while read -r old; do
      [[ $old =~ ^([a-z0-9-]+)-[0-9.]+-r[0-9]+\.apk$ ]]
      name=${BASH_REMATCH[1]}
      [[ " ${names[*]} " == *" $name "* ]]
      fetch -o "$work/$old" "$url/$old"
      "$apk" verify "${trusted[@]}" "$work/$old"
      if [[ -f $old ]]; then
        mkdir "$work/$old.root"
        "$apk" extract "${trusted[@]}" --destination "$work/$old.root" "$work/$old"
        diff -qr "$work/$name" "$work/$old.root" || { echo "Bump PKG_RELEASE for $name"; exit 1; }
      fi
      mv "$work/$old" "$old"
    done < "$work/latest"
  else
    [[ $status == 404 ]]
  fi
fi

# Index both revisions and record the current one for the next deployment.
printf '%s\n' "${packages[@]}" > latest
"$apk" mkndx "${trusted[@]}" --sign "$key" --output packages.adb ./*.apk

# Confirm a client using only this repository fetches the new package.
mkdir "$work/check"
"$apk" fetch "${trusted[@]}" --arch "$OPENWRT_ARCH" --no-cache \
  --repositories-file /dev/null --repository "file://$repo/packages.adb" \
  --output "$work/check" "${names[@]}"
for pkg in "${packages[@]}"; do
  cmp "$pkg" "$work/check/$pkg"
done
