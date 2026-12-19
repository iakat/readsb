FROM debian:trixie AS builder

ARG MARCH_AMD64="-march=znver4 -mtune=znver4"
ARG ZLIB_NG_VERSION=2.3.3
ARG ZLIB_NG_SHA256=f9c65aa9c852eb8255b636fd9f07ce1c406f061ec19a2e7d508b318ca0c907d1

SHELL ["/bin/bash", "-x", "-o", "pipefail", "-c"]
RUN apt-get update && \
    apt-get -y install --no-install-recommends \
    gcc make pkg-config libc6-dev \
    librtlsdr-dev libusb-1.0-0-dev \
    libzstd-dev libncurses-dev \
    wget ca-certificates && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# zlib-ng in zlib-compat mode (same API and ABI as zlib), linked statically into readsb
RUN wget --timeout 10 --tries=6 -O /tmp/zlib-ng.tar.gz https://github.com/zlib-ng/zlib-ng/archive/refs/tags/${ZLIB_NG_VERSION}.tar.gz && \
    echo "${ZLIB_NG_SHA256}  /tmp/zlib-ng.tar.gz" | sha256sum -c - && \
    mkdir /tmp/zlib-ng && tar xzf /tmp/zlib-ng.tar.gz -C /tmp/zlib-ng --strip-components=1 && \
    cd /tmp/zlib-ng && \
    ./configure --zlib-compat --static --prefix=/opt/zlib-ng && \
    make -j$(nproc) && make install && \
    rm -rf /tmp/zlib-ng /tmp/zlib-ng.tar.gz
ENV CPATH=/opt/zlib-ng/include LIBRARY_PATH=/opt/zlib-ng/lib

WORKDIR /src
COPY . /src

RUN [[ $(uname -m) == x86_64 ]] && MARCH=" $MARCH_AMD64" || MARCH="" && \
    mkdir -p /out/share/tar1090 && \
    make -j$(nproc) ZLIB_STATIC=yes RTLSDR=yes OPTIMIZE="-O2 $MARCH" && \
    mv readsb /out/readsb && \
    mv viewadsb /out/viewadsb && \
    make clean && \
    make -j$(nproc) ZLIB_STATIC=yes WITH_UUIDS=yes OPTIMIZE="-O2 $MARCH" && \
    mv readsb /out/readsb-with-uuids && \
    make clean && \
    make -j$(nproc) ZLIB_STATIC=yes PRINT_UUIDS=yes TRACKS_UUID=yes OPTIMIZE="-O2 $MARCH" && \
    mv readsb /out/readsb-uuid && \
    mv viewadsb /out/viewadsb-uuid && \
    wget --timeout 10 --tries=6 --retry-connrefused --retry-on-http-error=404,429,500,502,503,504 -O /out/share/tar1090/aircraft.csv.gz https://raw.githubusercontent.com/wiedehopf/tar1090-db/csv/aircraft.csv.gz

FROM debian:trixie-slim
RUN apt-get update && \
    apt-get -y install --no-install-recommends \
    librtlsdr0 libncurses6 libzstd1 libjemalloc2 && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* && \
    mkdir -p /run/readsb /usr/local/share/tar1090

COPY --from=builder /out/readsb /out/readsb-with-uuids /out/readsb-uuid /usr/local/bin/
COPY --from=builder /out/viewadsb /out/viewadsb-uuid /usr/local/bin/
COPY --from=builder /out/share/tar1090/aircraft.csv.gz /usr/local/share/tar1090/aircraft.csv.gz

ENV LD_PRELOAD=/usr/lib/x86_64-linux-gnu/libjemalloc.so.2
ENV MALLOC_CONF=narenas:1,tcache:false

ENTRYPOINT ["/usr/local/bin/readsb"]
