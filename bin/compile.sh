#!/bin/bash
set -e

# Activate Holy Build Box lib compiliation environment
source /hbb/activate

set -x 

# remove obsolete CentOS repos
cd /etc/yum.repos.d/
rm CentOS-Base.repo CentOS-SCLo-scl-rh.repo CentOS-SCLo-scl.repo CentOS-fasttrack.repo CentOS-x86_64-kernel.repo

yum install -y yum-plugin-ovl # fix for docker overlay fs
yum install -y xz

# determine arch
ARCH=$(uname -m)
if [[ $ARCH = *x86_64* ]]; then
        # container is 64-bit
        ARCH="x64"
elif [[ $ARCH = *i?86* ]]; then
        # container is 32-bit
        ARCH="x86"
fi


# download, compile, and install libaio as static library
cd ~
curl -fL https://deb.debian.org/debian/pool/main/liba/libaio/libaio_0.3.113.orig.tar.gz -o "libaio.tar.gz"
echo "2c44d1c5fd0d43752287c9ae1eb9c023f04ef848ea8d4aafa46e9aedb678200b  libaio.tar.gz" | sha256sum -c -
tar xf libaio.tar.gz
cd libaio-*/src
ENABLE_SHARED=0 make prefix=/hbb_exe install

# Activate Holy Build Box exe compilation environment
source /hbb_exe/activate

# download and compile fio
cd ~
curl -fL https://github.com/axboe/fio/archive/fio-3.42.tar.gz -o "fio.tar.gz"
echo "56b03497a918d07692257890fd759bf73168ad79df5be78a2bcbbdc8ce67895b  fio.tar.gz" | sha256sum -c -
tar xf fio.tar.gz
cd fio-fio-*
# fio >= 3.42 includes both linux/prctl.h and sys/prctl.h in backend.c, which
# conflicts under musl; sys/prctl.h alone is sufficient (harmless on glibc too)
sed -i '/#include <linux\/prctl.h>/d' backend.c
./configure --disable-native
make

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
./configure --disable-shared --disable-profiling
make

# verify no external shared library links
libcheck src/iperf3
# copy iperf binary to mounted dir
cp src/iperf3 "/io/iperf3_$ARCH"
