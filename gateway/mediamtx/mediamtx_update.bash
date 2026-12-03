ARCH="$(uname -m)"
case "$ARCH" in 
    x86_64) ARCH="amd64" ;;
    aarch64) ARCH="arm64" ;;
    armv7l) ARCH="arm" ;;
    *) echo "ERROR: unsupported architecture $ARCH" >&2; exit 1 ;;
esac

BASE_PATH="$HOME/.localrtsp/"
mkdir -p $BASE_PATH
BINARY_PATH="$BASE_PATH"mediamtx
CONFIG_PATH="$BASE_PATH"mediamtx.yml
LICENSE_PATH="$BASE_PATH"LICENSE
URL_BASE="https://raw.githubusercontent.com/duranctechind/duranc_bootstrap/master/gateway/mediamtx/"
SHA256_BINARY_URL="$URL_BASE"mediamtx_"$ARCH"_sha256
DOWNLOAD_BINARY_URL="$URL_BASE"mediamtx_"$ARCH"
CONFIG_VERSION_URL="$URL_BASE"CONF_VERSION
DOWNLOAD_CONF_URL="$URL_BASE"mediamtx.yml
LICENSE_URL="$URL_BASE"LICENSE

# Every download fails loudly (curl -f, retried) and the binary is checked against its published SHA-256 BEFORE it
# replaces anything (2 Dec 2026: GitHub answered one image build with "503 Service Unavailable", curl -s saved that
# page as the binary, and every gateway on that image ran MediaMTX FATAL "Syntax error: redirection unexpected").
# A failure exits non-zero, so an image build fails instead of shipping a broken file.
CURL="curl -fsSL --retry 5 --retry-delay 5"
fail() { echo "ERROR: $*" >&2; exit 1; }

CURRENT_BINARY_SHA256=""
sha_remote() { $CURL "$SHA256_BINARY_URL" | awk 'NR==1 { print tolower($1) }'; }
REMOTE_BINARY_SHA256="$(sha_remote)"
[[ "$REMOTE_BINARY_SHA256" =~ ^[0-9a-f]{64}$ ]] || fail "could not read the mediamtx SHA-256 ($SHA256_BINARY_URL)"
if [ -f "$BINARY_PATH" ]; then
    CURRENT_BINARY_SHA256="$(sha256sum "$BINARY_PATH" | awk '{ print $1 }')"
fi
if [ "$CURRENT_BINARY_SHA256" == "$REMOTE_BINARY_SHA256" ]; then
    echo "Mediamtx binary file is up to date"
else
    echo "Updating mediamtx binary file..."
    TMP_BINARY="$BINARY_PATH.download"
    # raw.githubusercontent caches each file separately for minutes: right after a push the hash and the binary can
    # disagree, so a mismatch re-reads both a few times before giving up
    for TRY in 1 2 3 4; do
        $CURL "$DOWNLOAD_BINARY_URL" -o "$TMP_BINARY" || { rm -f "$TMP_BINARY"; fail "mediamtx download failed - binary not replaced"; }
        GOT_SHA256="$(sha256sum "$TMP_BINARY" | awk '{ print $1 }')"
        [ "$GOT_SHA256" == "$REMOTE_BINARY_SHA256" ] && break
        [ "$TRY" == 4 ] && { rm -f "$TMP_BINARY"; fail "mediamtx SHA-256 $GOT_SHA256 is not $REMOTE_BINARY_SHA256 - binary not replaced"; }
        sleep 30
        REMOTE_BINARY_SHA256="$(sha_remote)"
        [[ "$REMOTE_BINARY_SHA256" =~ ^[0-9a-f]{64}$ ]] || { rm -f "$TMP_BINARY"; fail "could not read the mediamtx SHA-256 ($SHA256_BINARY_URL)"; }
    done
    chmod +x "$TMP_BINARY"
    # run it before it replaces the working one (review 3 Dec 2026)
    TMP_OUT="$("$TMP_BINARY" --version 2>&1)" || { rm -f "$TMP_BINARY"; fail "downloaded mediamtx does not run: $(echo "$TMP_OUT" | head -3) - binary not replaced"; }
    mv -f "$TMP_BINARY" "$BINARY_PATH"
fi
VERSION_OUT="$("$BINARY_PATH" --version 2>&1)" || fail "$BINARY_PATH does not run: $(echo "$VERSION_OUT" | head -3)"
echo "mediamtx $VERSION_OUT"

CURRENT_CONFIG_VERSION="0"
REMOTE_CONFIG_VERSION="$($CURL "$CONFIG_VERSION_URL" | tr -d '[:space:]')"
[[ "$REMOTE_CONFIG_VERSION" =~ ^[0-9]+$ ]] || fail "could not read the mediamtx config version ($CONFIG_VERSION_URL)"
if [ -f "$CONFIG_PATH" ]; then
    CURRENT_CONFIG_VERSION="$(sed -n '1p' $CONFIG_PATH | cut -d'=' -f2)"
fi
if [[ $CURRENT_CONFIG_VERSION =~ [^0-9]+ ]]; then
    CURRENT_CONFIG_VERSION="0"
fi
if [ $REMOTE_CONFIG_VERSION -gt $CURRENT_CONFIG_VERSION ]; then
    echo "Updating mediamtx configuration file... from "$CURRENT_CONFIG_VERSION" to  "$REMOTE_CONFIG_VERSION
    $CURL "$DOWNLOAD_CONF_URL" -o "$CONFIG_PATH.download" || { rm -f "$CONFIG_PATH.download"; fail "mediamtx config download failed"; }
    head -1 "$CONFIG_PATH.download" | grep -q "^#CONF_VERSION=" || { rm -f "$CONFIG_PATH.download"; fail "mediamtx config download is not a mediamtx.yml"; }
    PASSWORD=$(cat /dev/urandom | tr -dc 'a-zA-Z0-9' | fold -w 10 | head -n 1)
    sed -i "s/pass: PASSWORD_PLACEHOLDER/pass: $PASSWORD/g" "$CONFIG_PATH.download"
    mv -f "$CONFIG_PATH.download" "$CONFIG_PATH"
else
    echo "Mediamtx configuration file is up to date"
fi

echo "Updating mediamtx license file..."
$CURL "$LICENSE_URL" -o "$LICENSE_PATH" || echo "WARNING: mediamtx license file not downloaded" >&2
echo "Mediamtx install end."
