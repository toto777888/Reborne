#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SDK="${ANDROID_HOME:-$HOME/Android/Sdk}"
BT="$SDK/build-tools/36.0.0"
PLATFORM="$SDK/platforms/android-35/android.jar"
NDK_LIB="$SDK/ndk/27.3.13750724/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib"
BUILD="$ROOT/build"

rm -rf "$BUILD"
mkdir -p "$BUILD/obj" "$BUILD/apk/lib/arm64-v8a" "$BUILD/apk/lib/armeabi-v7a" "$BUILD/apk/lib/x86_64" \
         "$BUILD/classes" "$BUILD/res_flat" "$BUILD/gen" "$BUILD/pkg"

echo "[1/6] Assembling pure-ASM cores + pure-ASM Native UI (arm64-v8a, armeabi-v7a, x86_64)..."
clang -target aarch64-linux-android26 -c "$ROOT/native/reborn_arm64.s" -o "$BUILD/obj/reborn_arm64.o"
clang -target aarch64-linux-android26 -c "$ROOT/native/reborn_font_arm64.s" -o "$BUILD/obj/reborn_font_arm64.o"
clang -target aarch64-linux-android26 -c "$ROOT/native/reborn_ui_arm64.s" -o "$BUILD/obj/reborn_ui_arm64.o"
clang -target aarch64-linux-android26 -c "$ROOT/native/reborn_ui_tab1_arm64.s" -o "$BUILD/obj/reborn_ui_tab1_arm64.o"
ld.lld -shared -nostdlib -Bsymbolic --gc-sections -s --hash-style=gnu -z max-page-size=16384 -z noexecstack \
    -soname libreborn.so \
    "$BUILD/obj/reborn_arm64.o" "$BUILD/obj/reborn_font_arm64.o" \
    "$BUILD/obj/reborn_ui_arm64.o" "$BUILD/obj/reborn_ui_tab1_arm64.o" \
    -L"$NDK_LIB/aarch64-linux-android/26" -landroid \
    -o "$BUILD/apk/lib/arm64-v8a/libreborn.so"

clang -target armv7a-linux-androideabi26 -c "$ROOT/native/reborn_arm32.s" -o "$BUILD/obj/reborn_arm32.o"
ld.lld -shared -nostdlib -Bsymbolic --gc-sections -s --hash-style=gnu -z max-page-size=16384 -z noexecstack \
    -soname libreborn.so "$BUILD/obj/reborn_arm32.o" -o "$BUILD/apk/lib/armeabi-v7a/libreborn.so"

clang -target x86_64-linux-android26 -c "$ROOT/native/reborn_x86_64.s" -o "$BUILD/obj/reborn_x86_64.o"
ld.lld -shared -nostdlib -Bsymbolic --gc-sections -s --hash-style=gnu -z max-page-size=16384 -z noexecstack \
    -soname libreborn.so "$BUILD/obj/reborn_x86_64.o" -o "$BUILD/apk/lib/x86_64/libreborn.so"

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

echo "[5/6] Ultra-packing APK (7z max-deflate DEX/libs/res + stored 4B-aligned resources.arsc)..."
unzip -q "$BUILD/base_opt.apk" -d "$BUILD/pkg"
cp "$BUILD/apk/classes.dex" "$BUILD/pkg/"
cp -r "$BUILD/apk/lib" "$BUILD/pkg/"
(
    cd "$BUILD/pkg"
    7z a -bd -tzip -mx=0 "$BUILD/unaligned.apk" resources.arsc >/dev/null
    7z a -bd -tzip -mx=9 -mfb=258 -mpass=15 "$BUILD/unaligned.apk" AndroidManifest.xml classes.dex lib res >/dev/null
)

"$BT/zipalign" -f 4 "$BUILD/unaligned.apk" "$BUILD/aligned.apk"

echo "[6/6] Signing reborne.apk (APK Sig v2 only — API 26+)..."
KEYSTORE="$ROOT/reborn-debug.keystore"
if [ ! -f "$KEYSTORE" ]; then
    keytool -genkeypair -v -keystore "$KEYSTORE" -storepass reborn123 -keypass reborn123 \
        -alias reborn -keyalg RSA -keysize 2048 -validity 10000 \
        -dname "CN=Reborne, OU=Power, O=Reborne, L=Local, ST=Local, C=FR" >/dev/null 2>&1
fi
"$BT/apksigner" sign --ks "$KEYSTORE" --ks-pass pass:reborn123 --key-pass pass:reborn123 \
    --v1-signing-enabled false --v2-signing-enabled true --v3-signing-enabled false \
    --out "$ROOT/reborne.apk" "$BUILD/aligned.apk"
"$BT/apksigner" verify "$ROOT/reborne.apk"
rm -f "$ROOT/reborn.apk"

ls -lh "$ROOT/reborne.apk" "$BUILD/apk/classes.dex" "$BUILD/apk/lib/"*/libreborn.so
echo "DONE: $ROOT/reborne.apk"
