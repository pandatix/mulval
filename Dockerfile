# ── Stage 1: build XSB and MulVAL ─────────────────────────────────────────────
FROM ubuntu:26.04 AS builder

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential default-jdk flex bison \
    graphviz texlive-font-utils xutils-dev \
    git wget ca-certificates curl \
 && rm -rf /var/lib/apt/lists/*

# Clone XSB from Git — avoids SourceForge redirect unreliability
# Pin to the 5.0 tag for reproducibility
RUN git clone --depth 1 \
    https://github.com/flavioc/XSB.git /usr/local/lib/XSB \
    && cd /usr/local/lib/XSB \
    && git checkout bc9863eb4829c0faeb5b431b2b436c13730b5a3a

# configure lives in XSB/build/, not XSB/
# RUN cd /usr/local/lib/XSB/build \
#  && ./configure \
#  && ./makexsb
RUN cd /usr/local/lib/XSB/build \
 && ./configure \
 && sed -i 's/-Wall -pipe/-Wall -pipe -Wno-implicit-int -Wno-old-style-definition/' \
    ../config/x86_64-unknown-linux-gnu/emuMakefile \
 && ./makexsb

# Clone MulVAL and apply the Ubuntu 22.04 compatibility patch
RUN git clone https://github.com/risksense/mulval.git /opt/mulval \
 && cd /opt/mulval \
 && wget -qO- \
    "https://patch-diff.githubusercontent.com/raw/risksense/mulval/pull/9.patch" \
    | git apply - || true

ENV MULVALROOT=/opt/mulval
ENV PATH="${PATH}:/opt/mulval/bin:/opt/mulval/utils:/usr/local/lib/XSB/bin"

RUN cd /opt/mulval && make

# ── Stage 2: minimal runtime ───────────────────────────────────────────────────
FROM ubuntu:26.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    graphviz perl default-jre-headless \
 && rm -rf /var/lib/apt/lists/*

COPY --from=builder /usr/local/lib/XSB /usr/local/lib/XSB
COPY --from=builder /opt/mulval /opt/mulval

ENV MULVALROOT=/opt/mulval
ENV PATH="${PATH}:/opt/mulval/bin:/opt/mulval/utils:/usr/local/lib/XSB/bin"

WORKDIR /work
CMD ["sh"]
