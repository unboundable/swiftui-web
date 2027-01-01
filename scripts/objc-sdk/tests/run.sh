#!/usr/bin/env bash
# run.sh <sdk-target-dir> <wasmtime>: builds each C, C++, Objective-C and Objective-C++ program in this directory (a
# .arc.m one with ARC) with the threads SDK whose target directory (<bundle>/<sdk id>/wasm32-unknown-wasip1-threads)
# is given, using the compiler and linker options of its toolset.json, and runs it under that wasmtime with threads
# and exceptions on. Prints a PASS or FAIL line per program and exits 1 when any fails. TEST_SECONDS (default 120)
# stops a program that hangs. Then it checks that the compiler refuses each file in refused/.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
T="$(cd "${1:?usage: run.sh <sdk-target-dir> <wasmtime>}" && pwd)"
wasmtime="${2:?usage: run.sh <sdk-target-dir> <wasmtime>}"
usr="$T/swift.xctoolchain/usr"

toolset_options() {
  python3 -c 'import json, sys; print("\n".join(json.load(open(sys.argv[1]))[sys.argv[2]].get("extraCLIOptions", [])))' \
    "$T/toolset.json" "$1"
}
c_options=() cxx_options=() link_options=()
while IFS= read -r option; do c_options+=("$option"); done < <(toolset_options cCompiler)
while IFS= read -r option; do cxx_options+=("$option"); done < <(toolset_options cxxCompiler)
while IFS= read -r option; do link_options+=("-Wl,$option"); done < <(toolset_options linker)
common=(--target=wasm32-wasip1-threads --sysroot="$T/WASI.sdk" -resource-dir="$usr/lib/swift_static/clang" -O1)
objc=(-fobjc-exceptions -fblocks -fno-objc-arc)

out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
status=0
# link_and_run <program> [linker option]
link_and_run() {
  local name="$1" label="$1${2:+ with $2}" rc=0
  if ! "$usr/bin/clang++" "${common[@]}" "${cxx_options[@]}" "$out/$name.o" -lobjc "${link_options[@]}" ${2:+"-Wl,$2"} \
    -o "$out/$name.wasm" 2> "$out/$name.err"; then
    echo "FAIL $label: link, its whole output:"; sed 's/^/  /' "$out/$name.err"; status=1; return
  fi
  "$here/wasm-run.sh" "$wasmtime" "$out/$name.wasm" > "$out/$name.out" 2>&1 || rc=$?
  if [ "$rc" = 0 ]; then
    echo "PASS $label: $(tail -1 "$out/$name.out")"
  else
    echo "FAIL $label (exit $rc), its whole output:"; sed 's/^/  /' "$out/$name.out"; status=1
  fi
}
for src in "$here"/*.c "$here"/*.cpp "$here"/*.m "$here"/*.mm; do
  [ -f "$src" ] || continue
  name="$(basename "${src%.*}")"
  case "$src" in
    *.c) compile=("$usr/bin/clang" "${common[@]}" "${c_options[@]}") ;;
    *.arc.m) compile=("$usr/bin/clang" "${common[@]}" "${c_options[@]}" "${objc[@]}" -fobjc-arc) ;;
    *.m) compile=("$usr/bin/clang" "${common[@]}" "${c_options[@]}" "${objc[@]}") ;;
    *.cpp) compile=("$usr/bin/clang++" "${common[@]}" "${cxx_options[@]}") ;;
    *.mm) compile=("$usr/bin/clang++" "${common[@]}" "${cxx_options[@]}" "${objc[@]}") ;;
  esac
  if ! "${compile[@]}" -c "$src" -o "$out/$name.o" 2> "$out/$name.err"; then
    echo "FAIL $name: compile, its whole output:"; sed 's/^/  /' "$out/$name.err"; status=1; continue
  fi
  link_and_run "$name"
done
# Don't drop this second link: wasm-ld has two places that keep one record of each type, and the links above use only the other one.
link_and_run call_by_type --no-gc-sections
# Each file in refused/ holds code that cannot work on WebAssembly. Its first line is the error that the compiler must give, at the line
# of the cast: an app has many such casts, often from a macro of a library.
for src in "$here"/refused/*; do
  [ -f "$src" ] || continue
  name="refused/$(basename "$src")"
  expected="error: $(sed -n '1s|^// ||p' "$src")"
  line="$(grep -n ')objc_msgSend' "$src" | cut -d: -f1)"
  if "$usr/bin/clang" "${common[@]}" "${c_options[@]}" -c "$src" -o "$out/refused.o" 2> "$out/refused.err"; then
    echo "FAIL $name: it compiles"; status=1
  elif grep -F "$expected" "$out/refused.err" | grep -qF "$src:$line:"; then
    echo "PASS $name"
  else
    echo "FAIL $name: another error, its whole output:"; sed 's/^/  /' "$out/refused.err"; status=1
  fi
done
exit "$status"
