# syntax=docker/dockerfile:1
# check=skip=FromPlatformFlagConstDisallowed

# Simulation environment for darwin: ngspice with OSDI support, the IHP SG13G2
# open PDK with its Verilog-A models compiled by OpenVAF-Reloaded, and a Python venv.
#
# The image must run on CPUs without x86-64-v2 (gitlab-runner01 at fing is one),
# so nothing in it may be compiled for the build machine's CPU.

ARG UBUNTU_VERSION=24.04
ARG NGSPICE_VERSION=ngspice-46
# OpenVAF-Reloaded, not the original OpenVAF: 23.5.0 crashes on --target_cpu.
ARG OPENVAF_VERSION=v24.0.2mob
ARG OPENVAF_SHA256=b12b7b1726d103e18c2588c3a1f91f8475cf03df8a3bde14d919797d221e3110
ARG PDK_COMMIT=f7aa209403076543d9c31f43f039e22cf04f424a

FROM --platform=linux/amd64 ubuntu:${UBUNTU_VERSION} AS builder

ARG NGSPICE_VERSION
ARG OPENVAF_VERSION
ARG OPENVAF_SHA256
ARG PDK_COMMIT
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential autoconf automake libtool bison flex \
        libreadline-dev libfftw3-dev \
        git ca-certificates wget \
    && rm -rf /var/lib/apt/lists/*

RUN git clone --depth 1 --branch ${NGSPICE_VERSION} \
        https://git.code.sf.net/p/ngspice/ngspice /tmp/ngspice \
    && cd /tmp/ngspice \
    && ./autogen.sh \
    && ./configure --prefix=/opt/ngspice --enable-osdi --enable-pss \
                   --without-x --with-readline=yes --disable-debug \
    && make -j"$(nproc)" \
    && make install

# The openvaf-r release binary links against Ubuntu 24.04's LLVM 18.
RUN apt-get update && apt-get install -y --no-install-recommends libllvm18 \
    && rm -rf /var/lib/apt/lists/* \
    && wget -q https://github.com/OpenVAF/OpenVAF-Reloaded/releases/download/${OPENVAF_VERSION}/openvaf-r-${OPENVAF_VERSION}-linux-x86_64.tar.gz \
        -O /tmp/openvaf-r.tar.gz \
    && echo "${OPENVAF_SHA256}  /tmp/openvaf-r.tar.gz" | sha256sum -c - \
    && tar -xzf /tmp/openvaf-r.tar.gz -C /tmp \
    && install -m 755 /tmp/openvaf-r-${OPENVAF_VERSION}-linux-x86_64/bin/openvaf-r /usr/local/bin/openvaf-r \
    && openvaf-r --version

WORKDIR /opt/pdk/IHP-Open-PDK
RUN git init -q \
    && git remote add origin https://github.com/IHP-GmbH/IHP-Open-PDK.git \
    && git fetch -q --depth 1 origin ${PDK_COMMIT} \
    && git checkout -q FETCH_HEAD

# OpenVAF compiles for the build machine's CPU ("native") unless told otherwise.
# Patch the PDK script to build generic code, and fail if the patch stops
# matching all four model lines. The script ignores compiler errors, so check
# that every model was built.
RUN cd ihp-sg13g2/libs.tech/verilog-a \
    && sed -i 's/^\$COMPILER /$COMPILER --target_cpu generic /' openvaf-compile-va.sh \
    && test "$(grep -c -- '--target_cpu generic' openvaf-compile-va.sh)" -eq 4 \
    && ./openvaf-compile-va.sh \
    && for m in psp103 psp103_nqs r3_cmc mosvar; do \
           test -s ../ngspice/osdi/$m.osdi || { echo "missing $m.osdi" >&2; exit 1; }; \
       done


FROM --platform=linux/amd64 ubuntu:${UBUNTU_VERSION} AS env

ARG NGSPICE_VERSION
ARG OPENVAF_VERSION
ARG PDK_COMMIT
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        libreadline8t64 libfftw3-double3 libgomp1 \
        python3 python3-venv \
    && rm -rf /var/lib/apt/lists/*

COPY --from=builder /opt/ngspice /opt/ngspice

ARG PDK_DIR=/opt/pdk/IHP-Open-PDK
COPY --from=builder ${PDK_DIR}/LICENSE ${PDK_DIR}/LICENSE
COPY --from=builder ${PDK_DIR}/ihp-sg13g2/libs.tech/ngspice ${PDK_DIR}/ihp-sg13g2/libs.tech/ngspice
COPY --from=builder ${PDK_DIR}/ihp-sg13g2/libs.ref/sg13g2_stdcell/spice ${PDK_DIR}/ihp-sg13g2/libs.ref/sg13g2_stdcell/spice
COPY --from=builder ${PDK_DIR}/ihp-sg13g2/libs.ref/sg13g2_io/spice ${PDK_DIR}/ihp-sg13g2/libs.ref/sg13g2_io/spice

RUN install -d -o ubuntu -g ubuntu /opt/venv
USER ubuntu

# Keep numpy below 2.4: newer x86_64 wheels require an x86-64-v2 CPU.
RUN python3 -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir numpy==2.3.1 matplotlib==3.10.3 pytest==9.2.0

ENV PDK_ROOT=${PDK_DIR} \
    PDK=ihp-sg13g2 \
    SPICE_USERINIT_DIR=${PDK_DIR}/ihp-sg13g2/libs.tech/ngspice \
    PATH=/opt/venv/bin:/opt/ngspice/bin:${PATH}

LABEL org.opencontainers.image.title="darwin-env" \
      org.opencontainers.image.description="ngspice and the IHP SG13G2 PDK, for analog circuit optimization with darwin" \
      org.opencontainers.image.source="https://github.com/juliaazziz/darwin-env" \
      org.opencontainers.image.licenses="Apache-2.0" \
      darwin-env.ngspice.version="${NGSPICE_VERSION}" \
      darwin-env.openvaf.version="${OPENVAF_VERSION}" \
      darwin-env.pdk.commit="${PDK_COMMIT}"

COPY smoke_test.sp /opt/darwin-env/smoke_test.sp
RUN ngspice -b /opt/darwin-env/smoke_test.sp | grep -q "id_max"

WORKDIR /work

CMD ["bash"]
