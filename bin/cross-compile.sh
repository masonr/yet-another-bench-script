#!/bin/bash
set -e

# Activate Holy Build Box lib compiliation environment
source /hbb/activate

set -x 

# remove obsolete CentOS repos
cd /etc/yum.repos.d/
rm -f CentOS-Base.repo CentOS-SCLo-scl-rh.repo CentOS-SCLo-scl.repo CentOS-fasttrack.repo CentOS-x86_64-kernel.repo

yum install -y yum-plugin-ovl # fix for docker overlay fs
yum install -y xz

# download musl cross compilation toolchain - mirrored as a release asset on the
# repo since musl.cc blocks GitHub Actions IP ranges (musl.cc fallback kept) - and
# verify it against the pinned hash before extracting
case "${CROSS}" in
	x86_64-linux-musl) TOOLCHAIN_SHA256="c5d410d9f82a4f24c549fe5d24f988f85b2679b452413a9f7e5f7b956f2fe7ea" ;;
	i686-linux-musl) TOOLCHAIN_SHA256="93bd5504d5d0349258c43d7a668b506acbd627d31c0843a96e4b4c47b27a0180" ;;
	aarch64-linux-musl) TOOLCHAIN_SHA256="c909817856d6ceda86aa510894fa3527eac7989f0ef6e87b5721c58737a06c38" ;;
	arm-linux-musleabihf) TOOLCHAIN_SHA256="11e155a090789c854afb5d91e57c81f441ccdb92f7f277789c3a6d5884a68e58" ;;
	riscv64-linux-musl) TOOLCHAIN_SHA256="db0bc413bd4a93f2012cc74b9ba0c4af29d8bc18b88e9c61998738ccb918604b" ;;
	*) echo "No pinned toolchain hash for CROSS=${CROSS}"; exit 1 ;;
esac
cd ~
curl -fL -4 --retry 5 --retry-delay 2 --connect-timeout 15 "https://github.com/masonr/yet-another-bench-script/releases/download/toolchains/${CROSS}-cross.tgz" -o "${CROSS}-cross.tgz" \
	|| curl -fL -4 --retry 5 --retry-delay 2 --connect-timeout 15 "https://musl.cc/${CROSS}-cross.tgz" -o "${CROSS}-cross.tgz"
echo "${TOOLCHAIN_SHA256}  ${CROSS}-cross.tgz" | sha256sum -c -
tar xf "${CROSS}-cross.tgz"

# download, compile, and install libaio as static library
cd ~
curl -fL https://deb.debian.org/debian/pool/main/liba/libaio/libaio_0.3.113.orig.tar.gz -o "libaio.tar.gz"
echo "2c44d1c5fd0d43752287c9ae1eb9c023f04ef848ea8d4aafa46e9aedb678200b  libaio.tar.gz" | sha256sum -c -
tar xf libaio.tar.gz
cd libaio-*/src
CC=/root/${CROSS}-cross/bin/${CROSS}-gcc ENABLE_SHARED=0 make prefix=/hbb_exe install

# Activate Holy Build Box exe compilation environment
source /hbb_exe/activate

# download and compile fio
cd ~
curl -fL https://github.com/axboe/fio/archive/fio-3.42.tar.gz -o "fio.tar.gz"
echo "56b03497a918d07692257890fd759bf73168ad79df5be78a2bcbbdc8ce67895b  fio.tar.gz" | sha256sum -c -
tar xf fio.tar.gz
cd fio-fio-*
# fio >= 3.42 includes both linux/prctl.h and sys/prctl.h in backend.c, which
# conflicts under musl; sys/prctl.h alone is sufficient
sed -i '/#include <linux\/prctl.h>/d' backend.c
CC=/root/${CROSS}-cross/bin/${CROSS}-gcc ./configure --disable-native --build-static
# link against libatomic for 32-bit/ARM targets that lack native 64-bit atomics; -no-pie forces a
# classic static executable on default-PIE toolchains (riscv64), where a static-PIE fails to link
make EXTLIBS+=' -latomic -no-pie'

# verify no external shared library links
libcheck fio
# copy fio binary to mounted dir
cp fio "/io/fio_$ARCH"

# download and compile iperf
cd ~
curl -fL https://github.com/esnet/iperf/archive/3.21.tar.gz -o "iperf.tar.gz"
echo "dd289b6700d3bc33eda7fa3ce6db217d6ca42239edbcb2e7f152bf7bf5c8a5aa  iperf.tar.gz" | sha256sum -c -
tar xf iperf.tar.gz
cd iperf-*
# -no-pie must be set via LDFLAGS at configure time (passing it to make overrides automake's LDFLAGS and
# drops --static); on default-PIE toolchains (riscv64) a static-PIE iperf3 links but segfaults at runtime
LDFLAGS="${LDFLAGS} -no-pie" CC=/root/${CROSS}-cross/bin/${CROSS}-gcc ./configure --disable-shared --disable-profiling --build x86_64-pc-linux-gnu --host "${HOST}" --with-openssl=no --enable-static-bin
# remove libatomic.la so libtool links the static libatomic.a rather than
# attempting to link libatomic.so into the static binary (breaks arm32 builds)
rm -f "/root/${CROSS}-cross/${CROSS}/lib/libatomic.la"
make

# verify no external shared library links
libcheck src/iperf3
# copy iperf binary to mounted dir
cp src/iperf3 "/io/iperf3_$ARCH"
