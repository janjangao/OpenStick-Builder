# Build OpenStick images on any host with Docker, including macOS and
# Windows where the scripts cannot run directly.
#
#   docker build --platform linux/arm64 -t openstick-builder .
#   docker run --privileged --rm -v "$PWD/out:/out" openstick-builder [board...]
#
# --privileged is required: the image files are loop-mounted while building.
# linux/arm64 runs natively on Apple Silicon; on x86 hosts leave out
# --platform and install_deps.sh brings in qemu-user.

FROM debian:trixie

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates git \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build
COPY . .

# build_images.sh removes ./files when it starts, so the host directory
# cannot be mounted there; the results are copied to the /out mount instead
ENTRYPOINT ["/bin/sh", "-c", "./build.sh \"$@\" && mkdir -p /out && cp -a files/. /out/", "--"]
