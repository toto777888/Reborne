#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"

# Auto-detect newest installed Android build-tools, platform (API >= 34), and NDK (overridable via env)
BT="${ANDROID_BUILD_TOOLS:-$(ls -d "$SDK"/build-tools/* 2>/dev/null | sort -V | tail -n1)}"
PLATFORM="${ANDROID_PLATFORM:-$(ls -d "$SDK"/platforms/android-*/android.jar 2>/dev/null | sort -V | tail -n1)}"
NDK_DIR="${ANDROID_NDK_HOME:-$(ls -d "$SDK"/ndk/* 2>/dev/null | sort -V | tail -n1)}"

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

"$NDK_BIN/clang" -target aarch64-linux-android26 -c "$ROOT/native/reborn_arm64.s" -o "$BUILD/obj/reborn_arm64.o"
"$NDK_BIN/clang" -target aarch64-linux-android26 -c "$ROOT/native/reborn_font_arm64.s" -o "$BUILD/obj/reborn_font_arm64.o"
"$NDK_BIN/clang" -target aarch64-linux-android26 -c "$ROOT/native/reborn_ui_arm64.s" -o "$BUILD/obj/reborn_ui_arm64.o"
"$NDK_BIN/clang" -target aarch64-linux-android26 -c "$ROOT/native/reborn_ui_tab1_arm64.s" -o "$BUILD/obj/reborn_ui_tab1_arm64.o"
"$NDK_BIN/ld.lld" -shared -nostdlib -Bsymbolic --gc-sections -s --hash-style=gnu \
    --version-script="$BUILD/exports.map" \
    -z max-page-size=16384 -z noexecstack \
    -soname libreborn.so \
    "$BUILD/obj/reborn_arm64.o" "$BUILD/obj/reborn_font_arm64.o" \
    "$BUILD/obj/reborn_ui_arm64.o" "$BUILD/obj/reborn_ui_tab1_arm64.o" \
    -L"$NDK_LIB/aarch64-linux-android/26" -landroid \
    -o "$BUILD/apk/lib/arm64-v8a/libreborn.so"
"$NDK_BIN/llvm-objcopy" --remove-section=.comment "$BUILD/apk/lib/arm64-v8a/libreborn.so"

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
find "$ROOT/src" "$BUILD/gen" -name "*.java" > "$BUILD/sources.txt"
javac -g:none --release 11 -classpath "$PLATFORM" -d "$BUILD/classes" @"$BUILD/sources.txt"

echo "[4/6] Shrinking & optimizing bytecode to DEX with R8..."
find "$BUILD/classes" -name "*.class" > "$BUILD/classes.txt"
java -cp "$BT/lib/d8.jar" com.android.tools.r8.R8 \
    --release --min-api 26 --lib "$PLATFORM" \
    --pg-conf "$ROOT/proguard-rules.pro" \
    --output "$BUILD/apk" @"$BUILD/classes.txt"

echo "[5/6] Ultra-packing APK (0-extraction 16KB-aligned mmap .so + zero-gap entry order)..."
unzip -q "$BUILD/base_opt.apk" -d "$BUILD/pkg"
cp "$BUILD/apk/classes.dex" "$BUILD/pkg/"
cp -r "$BUILD/apk/lib" "$BUILD/pkg/"
(
    cd "$BUILD/pkg"
    # Pack compressed entries FIRST, then stored resources.arsc & libreborn.so LAST for clean 16 KB page alignment
    7z a -bd -tzip -mx=9 -mfb=258 -mpass=15 "$BUILD/unaligned.apk" AndroidManifest.xml classes.dex res >/dev/null
    python3 -c 'import zipfile; z=zipfile.ZipFile("'"$BUILD/unaligned.apk"'","a"); z.write("resources.arsc",compress_type=zipfile.ZIP_STORED); z.write("lib/arm64-v8a/libreborn.so",compress_type=zipfile.ZIP_STORED); z.close()'
)

"$BT/zipalign" -P 16 -f 4 "$BUILD/unaligned.apk" "$BUILD/aligned.apk"

echo "[6/6] Signing reborne.apk (APK Sig v2 only — API 26+)..."
KEYSTORE="${KEYSTORE:-$ROOT/reborn-debug.keystore}"
KEY_ALIAS="${KEY_ALIAS:-reborn}"
KEYSTORE_PASS="${KEYSTORE_PASS:-reborn123}"
KEY_PASS="${KEY_PASS:-$KEYSTORE_PASS}"
if [ ! -f "$KEYSTORE" ]; then
    keytool -genkeypair -v -keystore "$KEYSTORE" -storepass "$KEYSTORE_PASS" -keypass "$KEY_PASS" \
        -alias "$KEY_ALIAS" -keyalg RSA -keysize 2048 -validity 10000 \
        -dname "CN=Reborne, OU=Power, O=Reborne, L=Local, ST=Local, C=FR" >/dev/null 2>&1
fi
"$BT/apksigner" sign --ks "$KEYSTORE" --ks-pass "pass:$KEYSTORE_PASS" --key-pass "pass:$KEY_PASS" \
    --v1-signing-enabled false --v2-signing-enabled true --v3-signing-enabled false \
    --out "$ROOT/reborne.apk" "$BUILD/aligned.apk"
"$BT/apksigner" verify "$ROOT/reborne.apk"
rm -f "$ROOT/reborne.apk.idsig"

ls -lh "$ROOT/reborne.apk" "$BUILD/apk/classes.dex" "$BUILD/apk/lib/arm64-v8a/libreborn.so"
echo "DONE: $ROOT/reborne.apk"
