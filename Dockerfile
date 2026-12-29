# Base images are pinned by digest. Dependabot proposes the updates.
FROM ghcr.io/astral-sh/uv:0.14.0@sha256:63f073253f2826c7776cfd6072c08003422c4ada0ed87c7edc734ad2358f2c7f AS uv

FROM nvidia/cuda:13.5.1-devel-ubuntu24.04@sha256:eb219cfc50a7073426a21de46fdd8756394ca71ed115b6a33963536ceb199971 AS builder

# Upstream release to build, without the leading "v" (required).
ARG BASALT_VERSION
# Optional: the commit the release tag must point to.
ARG BASALT_COMMIT=
# Engines to build: "all" (every engine upstream has not deprecated, new ones
# included) or a semicolon list of architecture ids.
ARG BASALT_MODELS=all

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates cmake git ninja-build python3 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/basalt
RUN test -n "${BASALT_VERSION}" || { echo "BASALT_VERSION is required" >&2; exit 1; } \
    && git clone --depth 1 --branch "v${BASALT_VERSION}" \
        https://github.com/jesdga95/basalt.git . \
    && if [ -n "${BASALT_COMMIT}" ]; then test "$(git rev-parse HEAD)" = "${BASALT_COMMIT}"; fi

RUN cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DBASALT_MODELS="${BASALT_MODELS}" \
    && UV_PYTHON=/usr/bin/python3 UV_PYTHON_PREFERENCE=only-system UV_PYTHON_DOWNLOADS=never \
       cmake --build build -j"$(nproc)"
# Web-only parts of the docs, removed after the build: it would otherwise stamp
# the checkout as modified.
RUN rm -rf docs/img docs/community docs/assets

FROM nvidia/cuda:13.5.1-runtime-ubuntu24.04@sha256:3cc4d3a61405857af7a8454514808b8b7b54ff5382a0aeab99eeabe1b2512b5e

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates curl libavcodec60 libavformat60 libavutil58 libswscale7 \
        python3 \
    && rm -rf /var/lib/apt/lists/*

# The hf CLI, installed from a hash-locked requirements file into its own venv.
COPY --from=uv /uv /usr/local/bin/uv
COPY hf/requirements.txt /tmp/hf-requirements.txt
RUN export UV_PYTHON_DOWNLOADS=never UV_NO_CACHE=1 \
    && uv venv --python /usr/bin/python3 /opt/hf \
    && uv pip install --python /opt/hf/bin/python --require-hashes -r /tmp/hf-requirements.txt \
    && ln -s /opt/hf/bin/hf /usr/local/bin/hf \
    && rm /usr/local/bin/uv /tmp/hf-requirements.txt

WORKDIR /opt/basalt

COPY --from=builder /opt/basalt/.venv            /opt/basalt/.venv
COPY --from=builder /opt/basalt/bin              /opt/basalt/bin
COPY --from=builder /opt/basalt/serve            /opt/basalt/serve
COPY --from=builder /opt/basalt/tools            /opt/basalt/tools
COPY --from=builder /opt/basalt/data             /opt/basalt/data
# Read by Salty, the web console's assistant: without it he is switched off.
COPY --from=builder /opt/basalt/docs             /opt/basalt/docs
COPY --from=builder /opt/basalt/pyproject.toml \
                    /opt/basalt/uv.lock \
                    /opt/basalt/
COPY --from=builder /opt/basalt/LICENSE \
                    /opt/basalt/THIRD_PARTY_LICENSES \
                    /opt/basalt/

RUN python3 -m compileall -q -j 0 --invalidation-mode unchecked-hash \
        /opt/basalt/serve /opt/basalt/tools /opt/basalt/.venv/lib

# The ubuntu base's own uid 1000 user gives way to basalt, which owns /data and
# nothing else: the tree under /opt/basalt stays root's.
RUN if getent passwd ubuntu >/dev/null; then userdel ubuntu && rm -rf /home/ubuntu; fi \
    && if getent group ubuntu >/dev/null; then groupdel ubuntu; fi \
    && groupadd --gid 1000 basalt \
    && useradd --uid 1000 --gid basalt --home-dir /data --no-create-home --shell /usr/sbin/nologin basalt \
    && mkdir -p /data /models \
    && chown basalt:basalt /data

ENV HOME=/data \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH=/opt/basalt/bin:$PATH

USER 1000:1000

# Check the imports the server and the hf CLI need.
RUN .venv/bin/python -c "import serve.doctor" && hf --help >/dev/null

EXPOSE 8080

ENTRYPOINT ["basalt"]
