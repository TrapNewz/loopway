#!/bin/bash
# Builds the OpenVPN library behind `openvpn.h`, in build/openvpn/<where>/libovpn.a:
#   OpenVPN/build.sh iphoneos iphonesimulator   needs a Mac with Xcode
#   OpenVPN/build.sh linux                      also the client that `test/test.sh` uses. Needs clang
# The code of others comes from where it is made, at the commits in sources.txt.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$(cd "$here/.." && pwd)/build/openvpn
code=$out/code
mkdir -p "$code"

fetch() { # name, address, commit
  [ "$(git -C "$code/$1" rev-parse HEAD 2> /dev/null)" = "$3" ] && return
  rm -rf "${code:?}/$1"
  git init -q "$code/$1"
  for pause in 2 10 30 0; do
    # By its hash: whatever else comes isn't it.
    git -C "$code/$1" fetch -q --depth 1 "$2" "$3" && break
    [ $pause = 0 ] && exit 1
    sleep $pause
  done
  git -C "$code/$1" -c advice.detachedHead=false checkout -q FETCH_HEAD
}
pids=()
while read -r name address commit _; do
  fetch "$name" "$address" "$commit" &
  pids+=($!)
done < "$here/sources.txt"
for pid in "${pids[@]}"; do wait "$pid"; done

include=(-I"$here/Sources/COpenVPN/include" -I"$code/openvpn3" -I"$code/asio/include" -I"$code/asio/asio/include" -I"$code/fmt/include"
  -I"$code/jsoncpp/include" -I"$code/xxhash" -I"$code/lz4/lib" -I"$code/mbedtls/include")
define=(-DUSE_ASIO -DASIO_STANDALONE -DASIO_NO_DEPRECATED -DUSE_MBEDTLS "-DMBEDTLS_USER_CONFIG_FILE=\"$here/mbedtls.h\"" -DHAVE_LZ4
  -DLZ4_DISABLE_DEPRECATE_WARNINGS -DHAVE_JSONCPP -DFMT_HEADER_ONLY -DXXH_INLINE_ALL -DUSE_TUN_BUILDER -DOPENVPN_COMMAND_PUSH)
# Only Loopway's own functions can be seen from outside.
common=(-Os -ffunction-sections -fdata-sections -fvisibility=hidden -w)

for where in "$@"; do
  objects=$out/$where/objects
  rm -rf "$objects"
  mkdir -p "$objects"
  case $where in
    iphoneos | iphonesimulator)
      target=arm64-apple-ios26.0
      [ "$where" = iphonesimulator ] && target+=-simulator
      tools=(xcrun --sdk "$where")
      flags=("${common[@]}" -target $target -isysroot "$(xcrun --sdk "$where" --show-sdk-path)")
      ;;
    linux)
      tools=()
      # So that the tests go the same ways through the library as an iPhone.
      flags=("${common[@]}" -DOPENVPN_PLATFORM_IPHONE)
      ;;
    *) echo "What is $where?" >&2; exit 1 ;;
  esac
  export here code objects
  # One line for each file, and as many at a time as there are processors.
  {
    for file in "$code"/mbedtls/library/*.c; do echo "clang -I$code/mbedtls/library $file mbedtls-$(basename "$file" .c)"; done
    echo "clang -std=c11 $code/lz4/lib/lz4.c lz4"
    for file in "$code"/jsoncpp/src/lib_json/*.cpp; do echo "clang++ -std=c++20 $file $(basename "$file" .cpp)"; done
    echo "clang++ -std=c++20 $code/openvpn3/openvpn/crypto/data_epoch.cpp data_epoch"
    echo "clang++ -std=c++20 $here/openvpn.cpp openvpn"
    [ "$where" = linux ] && echo "clang++ -std=c++20 $here/test/client.cpp client" || true
  } > "$objects/all.txt"
  compile() { # compiler, option, file, name
    "${tools[@]}" "$1" "$2" "${flags[@]}" "${include[@]}" "${define[@]}" -c "$3" -o "$objects/$4.o"
  }
  running=()
  failed=0
  while read -r line; do
    # shellcheck disable=SC2086 # Four words on purpose.
    compile $line &
    running+=($!)
    if [ ${#running[@]} -ge "$(getconf _NPROCESSORS_ONLN)" ]; then
      wait "${running[0]}" || failed=1
      running=("${running[@]:1}")
    fi
  done < "$objects/all.txt"
  for pid in "${running[@]}"; do wait "$pid" || failed=1; done
  [ $failed = 0 ]
  rm -f "$out/$where/libovpn.a"
  if [ "$where" = linux ]; then
    mv "$objects/client.o" "$out/linux/client.o"
    ar rcs "$out/linux/libovpn.a" "$objects"/*.o
    clang++ -Wl,--gc-sections "$out/linux/client.o" "$out/linux/libovpn.a" -lpthread -o "$out/linux/client"
  else
    "${tools[@]}" libtool -static -no_warning_for_no_symbols -o "$out/$where/libovpn.a" "$objects"/*.o
  fi
  ls -lh "$out/$where/libovpn.a"
done
