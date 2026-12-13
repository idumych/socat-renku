#!/bin/sh
# Build socat for Renku arm64, inside the arm64 VM, and send the .hpkg back.
# Fetches its inputs from the host over QEMU's user network (10.0.2.2).
set -eu
HOST=10.0.2.2
SRC=http://$HOST:8000
cd /boot/home

echo "=== free space ==="
df -h /boot | tail -3

echo "=== dev packages ==="
pkgman install -y haiku_devel openssl3_devel readline_devel patch

echo "=== source ==="
rm -rf socat-1.8.1.3
wget -q -O socat.tar.gz "$SRC/socat-1.8.1.3.tar.gz"
wget -q -O haiku.patch  "$SRC/patches/socat-1.8.1.3-haiku.patch"
tar xzf socat.tar.gz
cd socat-1.8.1.3
patch -p1 < ../haiku.patch

echo "=== configure ==="
LIBS="-lnetwork" ./configure --prefix=/boot/system --enable-readline

echo "=== build ==="
make -j4

echo "=== it runs ==="
./socat -V | head -3
file socat 2>/dev/null || true

echo "=== smoke tests ==="
./socat -T5 TCP4-LISTEN:18540,reuseaddr,bind=127.0.0.1 EXEC:'/bin/tr a-z A-Z' &
sleep 2
echo "arm64-relay-ok" | ./socat -T5 - TCP4:127.0.0.1:18540
echo "arm64-exec-ok"  | ./socat -T5 - EXEC:'/bin/cat'
rm -f /tmp/as.sock
./socat -T5 UNIX-LISTEN:/tmp/as.sock EXEC:'/bin/cat' &
sleep 2
echo "arm64-unix-ok" | ./socat -T5 - UNIX-CONNECT:/tmp/as.sock

echo "=== package ==="
STAGE=/boot/home/socat-pkg
rm -rf "$STAGE"; mkdir -p "$STAGE/documentation/packages/socat"
make install DESTDIR="$STAGE" BINDEST=/bin MANDEST=/documentation/man
cp COPYING COPYING.OpenSSL README CHANGES FAQ "$STAGE/documentation/packages/socat/"
wget -q -O "$STAGE/.PackageInfo" "$SRC/packaging/PackageInfo.arm64"
cd "$STAGE"
mimeset -f bin/socat1 bin/filan bin/procan || true
package create -q /boot/home/socat-1.8.1.3-1-arm64.hpkg
ls -la /boot/home/socat-1.8.1.3-1-arm64.hpkg

echo "=== install it and test the installed binary ==="
pkgman install -y /boot/home/socat-1.8.1.3-1-arm64.hpkg
hash -r
/boot/system/bin/socat -V | head -3
/boot/system/bin/socat -T5 TCP4-LISTEN:18541,reuseaddr,bind=127.0.0.1 EXEC:'/bin/cat' &
sleep 2
echo "arm64-installed-ok" | /boot/system/bin/socat -T5 - TCP4:127.0.0.1:18541

echo "=== send the package back to the host ==="
/boot/system/bin/socat -u FILE:/boot/home/socat-1.8.1.3-1-arm64.hpkg TCP:$HOST:9000
echo "=== DONE ==="
