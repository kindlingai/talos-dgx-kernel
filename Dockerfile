# The dispram and sparkos-fabric services, each a static executable in its own Talos system extension.

FROM alpine:3.23 AS toolchain
RUN apk add --no-cache gcc musl-dev linux-headers

FROM toolchain AS dispram-build
ARG NVIDIA_VERSION
ARG TAG
ADD --checksum=sha256:fa1adc3bd2ffec9d543de4d32123e59bd4a57b3d9363cefa0f382dbc33e5d8e6 \
    https://codeload.github.com/NVIDIA/open-gpu-kernel-modules/tar.gz/refs/tags/${NVIDIA_VERSION} /nvidia.tar.gz
RUN mkdir /nvidia && tar -xzf /nvidia.tar.gz -C /nvidia --strip-components=1
COPY dispram /src
# The service's root is read-only, so it needs its mount points up front.
RUN set -eu; service=/extension/rootfs/usr/local/lib/containers/dispramd; \
    mkdir -p $service/dev $service/proc $service/sys $service/run/dispram; \
    gcc -std=gnu11 -O2 -Wall -Wextra -Werror -static -s -DNVIDIA_VERSION="\"${NVIDIA_VERSION}\"" \
        -I/nvidia/src/common/sdk/nvidia/inc -I/nvidia/kernel-open/common/inc -I/nvidia/src/nvidia/arch/nvalloc/unix/include \
        /src/dispramd.c -o $service/dispramd; \
    install -D -m 0644 /src/dispramd.yaml /extension/rootfs/usr/local/etc/containers/dispramd.yaml; \
    install -D -m 0644 /src/LICENSE /extension/rootfs/usr/local/share/licenses/dispram/LICENSE; \
    sed "s/@VERSION@/${NVIDIA_VERSION}-${TAG}/" /src/manifest.yaml > /extension/manifest.yaml

FROM toolchain AS sparkos-fabric-build
ARG TAG
COPY fabric /src
RUN set -eu; service=/extension/rootfs/usr/local/lib/containers/sparkos-fabric; \
    mkdir -p $service/dev $service/proc $service/sys $service/run; \
    gcc -std=gnu11 -O2 -Wall -Wextra -Werror -static -s /src/sparkos-fabric.c -o $service/sparkos-fabric; \
    install -D -m 0644 /src/sparkos-fabric.yaml /extension/rootfs/usr/local/etc/containers/sparkos-fabric.yaml; \
    install -D -m 0644 /src/LICENSE /extension/rootfs/usr/local/share/licenses/sparkos-fabric/LICENSE; \
    sed "s/@VERSION@/${TAG}/" /src/manifest.yaml > /extension/manifest.yaml

FROM scratch AS dispram
COPY --from=dispram-build /extension/ /

FROM scratch AS sparkos-fabric
COPY --from=sparkos-fabric-build /extension/ /
