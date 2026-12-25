# Shared by the SDK and ImageBuilder downloads.
OPENWRT_BRANCH=25.12
OPENWRT_TARGET=mediatek/filogic
OPENWRT_ARCH=aarch64_cortex-a53
OPENWRT_RELEASES=https://downloads.openwrt.org/releases
APK_REPOSITORY=https://m4ex.github.io/flint2

# Match stable releases only, then compare versions numerically.
resolve_version() {
  sed -nE 's/.*href="([0-9]{2}\.[0-9]{2}\.[0-9]+)\/".*/\1/p' |
    awk -v v="$1" 'v=="latest" || $0==v || index($0,v ".")==1' | sort -V | tail -1
}

openwrt_version() {
  local version
  version=$(fetch "$OPENWRT_RELEASES/" | resolve_version "$1") || return 1
  [[ -n $version ]] || { echo "No stable release matches $1" >&2; return 1; }
  echo "$version"
}

# The package repository is shared by all patch releases in a branch.
apk_path() {
  echo "openwrt-$1/$OPENWRT_ARCH/flint2"
}

# Require HTTPS for the original URL and every redirect.
fetch() {
  curl -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 20 --max-time 900 --retry 3 "$@"
}

verify_release() {
  local base=$1 work=$2 fpr=8A8BC12F46B836C0F9CDB36F1D53D1877742E911

  # Keep release verification independent of the user's GPG keyring.
  mkdir -m 700 "$work/gpg"
  fetch -o "$work/sha256sums" "$base/sha256sums"
  fetch -o "$work/sha256sums.asc" "$base/sha256sums.asc"
  fetch -o "$work/openwrt.asc" https://raw.githubusercontent.com/openwrt/keyring/master/gpg/0x1D53D1877742E911.asc
  gpg --batch --homedir "$work/gpg" --dearmor < "$work/openwrt.asc" > "$work/trusted.gpg"

  # A signing subkey is valid only under the pinned OpenWrt primary key.
  gpg --batch --homedir "$work/gpg" --no-default-keyring --keyring "$work/trusted.gpg" \
      --status-fd 1 --verify "$work/sha256sums.asc" "$work/sha256sums" > "$work/gpg.status"
  awk -v f="$fpr" '$2=="VALIDSIG" && $NF==f {ok=1} END{exit !ok}' "$work/gpg.status" || {
    echo 'Unexpected OpenWrt signing key' >&2
    exit 1
  }
}
