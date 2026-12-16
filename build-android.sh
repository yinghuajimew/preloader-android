#!/bin/sh
#
# 构建 libpreloader.so（Android arm64-v8a，静态链接 libc++）
#
# 为什么静态链接：
#   CMake 默认 ANDROID_STL=c++_shared，产出的 so 会依赖外部的
#   libc++_shared.so。APK 里没有这个库，加载器会去用游戏自带的那个
#   —— 它的版本往往比 NDK 里的旧很多（实测游戏 1.20M / NDK r26 1.74M）。
#
#   于是 preloader 用游戏版 libc++ 分配内存，调用方（同样是个 .so，
#   但静态链接了自己的 libc++）在析构时用的是另一套分配器，free() 收到
#   不属于自己的块直接 abort：
#     Pointer tag for 0x... was truncated
#     #01 free+96
#     #02 libpreloader.so (pl_resolve_signature+1752)
#
#   改成 c++_static 后不再依赖外部库，分配器来源唯一。
#
# 顺便 strip：带调试符号是 15MB，strip 后不到 2MB。
#
# 用法：
#   ./build-android.sh [NDK路径]
#   产物：build-static/libpreloader.so

set -e

CDIR=$(cd "$(dirname "$0")" && pwd)
cd "$CDIR"

NDK="${1:-${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}}"
if [ -z "$NDK" ]; then
    echo "请指定 NDK 路径，或设置 ANDROID_NDK_HOME" >&2
    echo "  例：./build-android.sh /path/to/android-ndk-r26b" >&2
    exit 1
fi

CMAKE="${CMAKE:-cmake}"
NINJA="${NINJA:-ninja}"

rm -rf build-static

"$CMAKE" -S . -B build-static -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI=arm64-v8a \
    -DANDROID_PLATFORM=android-21 \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_MAKE_PROGRAM="$NINJA" \
    -DANDROID_STL=c++_static \
    -DCMAKE_CXX_FLAGS_RELEASE="-O2 -DNDEBUG -fvisibility=hidden -fvisibility-inlines-hidden"

"$NINJA" -C build-static

# strip 掉调试符号（15MB -> ~2MB）
STRIP="$NDK/toolchains/llvm/prebuilt/$(uname -s | tr 'A-Z' 'a-z')-x86_64/bin/llvm-strip"
if [ -x "$STRIP" ]; then
    "$STRIP" --strip-unneeded build-static/libpreloader.so
else
    echo "警告：找不到 llvm-strip，产物会带调试符号（约 15MB）" >&2
fi

echo "OK -> $CDIR/build-static/libpreloader.so"
ls -la build-static/libpreloader.so
