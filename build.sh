#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
UNSIGNED="${UNSIGNED:-0}"
for arg in "$@"; do
    case "$arg" in
        --unsigned) UNSIGNED=1 ;;
    esac
done

# Auto-detect newest installed Android build-tools, platform (API >= 34), and NDK (overridable via env)
BT="${ANDROID_BUILD_TOOLS:-$(ls -d "$SDK"/build-tools/* 2>/dev/null | sort -V | tail -n1)}"
PLATFORM="${ANDROID_PLATFORM:-$(ls -d "$SDK"/platforms/android-*/android.jar 2>/dev/null | sort -V | tail -n1)}"
NDK_DIR="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-${NDK_HOME:-$(ls -d "$SDK"/ndk/* 2>/dev/null | sort -V | tail -n1)}}}"

if [ -z "$BT" ] || [ ! -x "$BT/aapt2" ]; then
    echo "ERROR: Android build-tools not found under $SDK/build-tools (set ANDROID_HOME or ANDROID_BUILD_TOOLS)." >&2
    exit 1
fi
if [ -z "$PLATFORM" ] || [ ! -f "$PLATFORM" ]; then
    echo "ERROR: Android platform android.jar not found under $SDK/platforms (set ANDROID_PLATFORM)." >&2
    exit 1
fi
if [ -z "$NDK_DIR" ] || [ ! -d "$NDK_DIR/toolchains/llvm/prebuilt" ]; then
    echo "ERROR: Android NDK not found under $SDK/ndk (set ANDROID_NDK_HOME)." >&2
    exit 1
fi

HOST_TAG="$(ls "$NDK_DIR/toolchains/llvm/prebuilt" | head -n1)"
NDK_BIN="$NDK_DIR/toolchains/llvm/prebuilt/$HOST_TAG/bin"
NDK_LIB="$NDK_DIR/toolchains/llvm/prebuilt/$HOST_TAG/sysroot/usr/lib"
BUILD="$ROOT/build"

rm -rf "$BUILD"
mkdir -p "$BUILD/obj" "$BUILD/apk/lib/arm64-v8a" "$BUILD/classes" "$BUILD/res_flat" "$BUILD/gen" "$BUILD/pkg"

echo "[1/6] Assembling pure-ASM core + HD Native UI (arm64-v8a, hidden internal syms)..."
cat > "$BUILD/exports.map" << 'EOF'
{
    global:
        Java_*;
    local:
        *;
};
EOF

"$NDK_BIN/clang" -target aarch64-linux-android26 -c "$ROOT/native/reborne_arm64.s" -o "$BUILD/obj/reborne_arm64.o"
"$NDK_BIN/clang" -target aarch64-linux-android26 -c "$ROOT/native/reborne_gpu_arm64.s" -o "$BUILD/obj/reborne_gpu_arm64.o"
"$NDK_BIN/clang" -target aarch64-linux-android26 -c "$ROOT/native/reborne_font_arm64.s" -o "$BUILD/obj/reborne_font_arm64.o"
"$NDK_BIN/clang" -target aarch64-linux-android26 -c "$ROOT/native/reborne_ui_arm64.s" -o "$BUILD/obj/reborne_ui_arm64.o"
"$NDK_BIN/clang" -target aarch64-linux-android26 -c "$ROOT/native/reborne_ui_tab1_arm64.s" -o "$BUILD/obj/reborne_ui_tab1_arm64.o"
"$NDK_BIN/ld.lld" -shared -nostdlib -Bsymbolic --gc-sections --icf=all -s --hash-style=gnu \
    --version-script="$BUILD/exports.map" \
    -z max-page-size=16384 -z noexecstack \
    -soname libreborne.so \
    "$BUILD/obj/reborne_arm64.o" "$BUILD/obj/reborne_gpu_arm64.o" "$BUILD/obj/reborne_font_arm64.o" \
    "$BUILD/obj/reborne_ui_arm64.o" "$BUILD/obj/reborne_ui_tab1_arm64.o" \
    -L"$NDK_LIB/aarch64-linux-android/26" -landroid -lEGL -lGLESv2 \
    -o "$BUILD/apk/lib/arm64-v8a/libreborne.so"
"$NDK_BIN/llvm-objcopy" --remove-section=.comment "$BUILD/apk/lib/arm64-v8a/libreborne.so"

echo "[2/6] Compiling & optimizing resources with aapt2..."
"$BT/aapt2" compile --dir "$ROOT/res" -o "$BUILD/res_flat/resources.zip"
"$BT/aapt2" link \
    -I "$PLATFORM" \
    --manifest "$ROOT/AndroidManifest.xml" \
    --java "$BUILD/gen" \
    -o "$BUILD/base.apk" \
    "$BUILD/res_flat/resources.zip"
"$BT/aapt2" optimize \
    --collapse-resource-names \
    --shorten-resource-paths \
    -o "$BUILD/base_opt.apk" \
    "$BUILD/base.apk"

echo "[3/6] Compiling stripped Java bytecode (-g:none, Java 11 -> minSdk 26)..."
find "$ROOT/src" "$BUILD/gen" -name "*.java" | LC_ALL=C sort > "$BUILD/sources.txt"
javac -g:none --release 11 -classpath "$PLATFORM" -d "$BUILD/classes" @"$BUILD/sources.txt"

echo "[4/6] Shrinking & optimizing bytecode to DEX with R8..."
find "$BUILD/classes" -name "*.class" | LC_ALL=C sort > "$BUILD/classes.txt"
java -cp "$BT/lib/d8.jar" com.android.tools.r8.R8 \
    --release --min-api 26 --lib "$PLATFORM" \
    --pg-conf "$ROOT/proguard-rules.pro" \
    --output "$BUILD/apk" @"$BUILD/classes.txt"

echo "[5/6] Ultra-packing APK (0-extraction 16KB-aligned mmap .so + optimal page packing)..."
unzip -q "$BUILD/base_opt.apk" -d "$BUILD/pkg"
cp "$BUILD/apk/classes.dex" "$BUILD/pkg/"
cp -r "$BUILD/apk/lib" "$BUILD/pkg/"
(
    cd "$BUILD/pkg"
    COMP_ZIP=""
    if command -v 7z >/dev/null 2>&1; then
        7z a -bd -tzip -mx=9 -mfb=258 -mpass=15 -mtc=off "$BUILD/comp.zip" AndroidManifest.xml classes.dex res >/dev/null
        COMP_ZIP="$BUILD/comp.zip"
    fi
    python3 - "$COMP_ZIP" "$BUILD/unaligned.apk" << 'PYEOF'
import os, struct, sys, zipfile, zlib

comp_path, out_path = sys.argv[1], sys.argv[2]
entries = []  # (name, method, flags, crc, comp_sz, uncomp_sz, raw_bytes, align)

if comp_path:
    with open(comp_path, "rb") as f:
        raw = f.read()
    with zipfile.ZipFile(comp_path, "r") as z:
        for info in z.infolist():
            if info.is_dir():
                continue
            off = info.header_offset
            nlen, elen = struct.unpack_from("<HH", raw, off + 26)
            doff = off + 30 + nlen + elen
            payload = raw[doff : doff + info.compress_size]
            entries.append((info.filename, info.compress_type, info.flag_bits & ~0x8, info.CRC,
                            info.compress_size, info.file_size, payload, 1))
else:
    # Pure-Python deterministic deflate fallback (zero external apt dependencies for F-Droid buildserver)
    files = ["AndroidManifest.xml", "classes.dex"]
    for r, _, fs in os.walk("res"):
        for fn in fs:
            files.append(os.path.join(r, fn).replace("\\", "/"))
    for fn in sorted(files):
        data = open(fn, "rb").read()
        c = zlib.compressobj(9, zlib.DEFLATED, -15)
        payload = c.compress(data) + c.flush()
        entries.append((fn, 8, 2, zlib.crc32(data) & 0xffffffff, len(payload), len(data), payload, 1))

entries.sort(key=lambda e: e[0])

for stored_name, align in [("resources.arsc", 4)]:
    data = open(stored_name, "rb").read()
    entries.append((stored_name, 0, 0, zlib.crc32(data) & 0xffffffff, len(data), len(data), data, align))

so_name = "lib/arm64-v8a/libreborne.so"
so_data = open(so_name, "rb").read()
so_entry = (so_name, 0, 0, zlib.crc32(so_data) & 0xffffffff, len(so_data), len(so_data), so_data, 16384)

def sim_cost(mask):
    pos = 0
    for i, e in enumerate(entries):
        if (mask >> i) & 1:
            hdr = 30 + len(e[0])
            pad = (- (pos + hdr)) % e[7] if e[7] > 1 else 0
            pos += hdr + pad + e[4]
    so_hdr = 30 + len(so_name)
    so_pad = (- (pos + so_hdr)) % 16384
    pos += so_hdr + so_pad + len(so_data)
    for i, e in enumerate(entries):
        if not ((mask >> i) & 1):
            hdr = 30 + len(e[0])
            pad = (- (pos + hdr)) % e[7] if e[7] > 1 else 0
            pos += hdr + pad + e[4]
    # apksigner v2 places Signing Block at next 4096-byte boundary (plus 4096 bytes for the block itself)
    sig_cd_off = ((pos + 4095) // 4096) * 4096 + 4096
    return (sig_cd_off, pos)

n = len(entries)
best_mask = (1 << n) - 1
best_cost = sim_cost(best_mask)
if n <= 16:
    for m in range(1 << n):
        c = sim_cost(m)
        if c < best_cost:
            best_cost, best_mask = c, m

ordered = [entries[i] for i in range(n) if (best_mask >> i) & 1]
ordered.append(so_entry)
ordered.extend(entries[i] for i in range(n) if not ((best_mask >> i) & 1))

with open(out_path, "wb") as out:
    cd = bytearray()
    for name, method, flags, crc, csz, usz, payload, _ in ordered:
        nb = name.encode("utf-8")
        off = out.tell()
        out.write(struct.pack("<IHHHHHIIIHH", 0x04034b50, 20, flags, method, 0, 0x0021, crc, csz, usz, len(nb), 0))
        out.write(nb)
        out.write(payload)
        cd.extend(struct.pack("<IHHHHHHIIIHHHHHII", 0x02014b50, 20, 20, flags, method, 0, 0x0021, crc, csz, usz,
                              len(nb), 0, 0, 0, 0, 0, off))
        cd.extend(nb)
    cd_off = out.tell()
    out.write(cd)
    out.write(struct.pack("<IHHHHIIH", 0x06054b50, 0, 0, len(ordered), len(ordered), len(cd), cd_off, 0))
PYEOF
)

"$BT/zipalign" -P 16 -f 4 "$BUILD/unaligned.apk" "$BUILD/reborne-unsigned.apk"
"$BT/zipalign" -c -P 16 4 "$BUILD/reborne-unsigned.apk"

if [ "$UNSIGNED" = "1" ]; then
    echo "[6/6] Skipping signing (UNSIGNED=1 — F-Droid buildserver mode)..."
    ls -lh "$BUILD/reborne-unsigned.apk" "$BUILD/apk/classes.dex" "$BUILD/apk/lib/arm64-v8a/libreborne.so"
    echo "DONE (unsigned): $BUILD/reborne-unsigned.apk"
    exit 0
fi

echo "[6/6] Signing reborne.apk (APK Sig v2 only — API 26+)..."
KEYSTORE="${KEYSTORE:-$ROOT/reborne-debug.keystore}"
KEY_ALIAS="${KEY_ALIAS:-reborne}"
KEYSTORE_PASS="${KEYSTORE_PASS:-reborne123}"
KEY_PASS="${KEY_PASS:-$KEYSTORE_PASS}"
if [ ! -f "$KEYSTORE" ]; then
    keytool -genkeypair -v -keystore "$KEYSTORE" -storepass "$KEYSTORE_PASS" -keypass "$KEY_PASS" \
        -alias "$KEY_ALIAS" -keyalg RSA -keysize 2048 -validity 10000 \
        -dname "CN=Reborne, OU=Power, O=Reborne, L=Local, ST=Local, C=FR" >/dev/null 2>&1
fi
"$BT/apksigner" sign --ks "$KEYSTORE" --ks-pass "pass:$KEYSTORE_PASS" --key-pass "pass:$KEY_PASS" \
    --v1-signing-enabled false --v2-signing-enabled true --v3-signing-enabled false \
    --out "$ROOT/reborne.apk" "$BUILD/reborne-unsigned.apk"
"$BT/apksigner" verify "$ROOT/reborne.apk"
"$BT/zipalign" -c -P 16 4 "$ROOT/reborne.apk"
rm -f "$ROOT/reborne.apk.idsig"

ls -lh "$ROOT/reborne.apk" "$BUILD/apk/classes.dex" "$BUILD/apk/lib/arm64-v8a/libreborne.so"
echo "DONE: $ROOT/reborne.apk"
