#!/bin/sh
# Build-time script of the bash32 kit: builds bash 3.2 from Apple's source.
#
# Usage: build.sh <commit> <output file>
#
# Needs gcc, make, git, byacc and autotools-dev. The commit id verifies what
# git fetches. The C code is from 2006: compat.h, xlocale.h and the flags below
# make it build with a current gcc and glibc.
set -eu

REPO=https://github.com/apple-oss-distributions/bash.git
KIT_DIR=$(cd "$(dirname "$0")" && pwd)

[ $# -eq 2 ] || { echo "Usage: build.sh <commit> <output file>" >&2; exit 2; }
commit=$1
output=$2

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

git init -q "$work"
git -C "$work" fetch -q --depth 1 "$REPO" "$commit"
git -C "$work" checkout -q FETCH_HEAD
cd "$work/bash-3.2"

# Those of 2002 in the source do not know arm64
cp /usr/share/misc/config.guess /usr/share/misc/config.sub support/

# git gives all files about the same time: without this, make may want
# autoconf for a configure that looks older than its source
touch configure

# Undeclared functions stay an error (-Werror): their results would be cut to
# an int, which crashes on 64 bit. Only configure's own tests are exempt, they
# rely on them, and so are the helper programs of the build.
old_c="-w -Wno-implicit-function-declaration -Wno-implicit-int -Wno-int-conversion -Wno-incompatible-pointer-types"
cflags="-O2 -std=gnu99 -fgnu89-inline -fcommon -D_GNU_SOURCE -I$KIT_DIR"
CFLAGS="$cflags $old_c" ./configure --build="$(sh support/config.guess)" \
    --without-bash-malloc --disable-nls
make bash YACC="byacc -d" \
    CFLAGS="$cflags -include $KIT_DIR/compat.h -w -Werror=implicit-function-declaration -Wno-implicit-int -Wno-int-conversion -Wno-incompatible-pointer-types" \
    CFLAGS_FOR_BUILD="-std=gnu89 -I$KIT_DIR $old_c"

strip bash
install -m 0755 bash "$output"
