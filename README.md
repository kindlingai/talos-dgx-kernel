# Talos for DGX Spark, 64 KiB pages

Talos v1.15.0 with a 64 KiB-page kernel and NVIDIA's open driver 595.112.13, for DGX Spark (arm64).

This is Sidero's own source and build. If you want 4 KiB pages, use a stock Talos image from
[factory.talos.dev](https://factory.talos.dev) instead. Talos 1.14 used an older custom build, last tagged `v1.14.8-dgx1022.13`.

## What differs from stock Talos

| Change | Where |
| --- | --- |
| 64 KiB pages, kernel release `7.3.10-talos-64k` | `64k.config` |
| `CONFIG_ACPI_TAD` disabled so `acpi-tad` does not steal `rtc0` from `rtc-efi` (GB10's `_SB.RTC` uses an unsupported FFH offset `0x04` and triggers a per-second `sync_hw_clock` error flood) | `64k.config` |
| `vmxnet3` (VMware network card) dropped, it does not support 64 KiB pages | `patches/talos.patch` |
| Three fixes to the open NVIDIA driver, all for 64 KiB kernels | `patches/nvidia/` |
| Kernel arguments `arm64.nobti` and `pci=pcie_bus_safe` | `Makefile` |
| [dispram](dispram/README.md) service: lends the 2 GB reserved for the display to CUDA programs | `dispram/` |
| [sparkos-fabric](fabric/README.md) service: addresses the ConnectX ports by what each cable reaches; off until configured | `fabric/` |

The driver fixes:

- **0001**, by Matt Mastracci: CUDA copies from ordinary CPU memory could fault forever on a page the CPU had just filled.
- **0002**, by Christopher Owen
  ([dgx-spark-memory-saver](https://github.com/christopherowen/dgx-spark-memory-saver)): each small GPU page table
  used a whole 64 KiB page. Sixteen now share one, which saved about 3 GiB with a model loaded on driver 580.
- **0003**, by maxspevack ([NVIDIA#1269](https://github.com/NVIDIA/open-gpu-kernel-modules/issues/1269)): GPU
  allocations of 4 GiB or more faulted just below each 4 GiB boundary. Reported fixed in driver 620.85.02.

The installer includes the driver and Sidero's stock `nvidia-container-toolkit-production` extension.

## Build

On arm64 Linux with Docker, make, git and openssl:

```sh
docker run -d -p 5005:5000 registry:2
docker buildx create --use --driver-opt network=host
make    # writes _out/installer-arm64.tar
```

`make` generates a key in `.work/` and signs the kernel's modules and the NVIDIA driver with it.

## Release

Push a tag such as `v1.15.0-64k.1`. CI builds the installer and pushes it to
`ghcr.io/kindlingai/talos-dgx-kernel/installer:<tag>`. Then, per node:

```sh
talosctl upgrade -n <node> --reboot-mode powercycle --image ghcr.io/kindlingai/talos-dgx-kernel/installer:<tag>
```

Keep `--reboot-mode powercycle` when the NVIDIA driver version changes. Talos otherwise restarts without a full power
cycle, which can leave the GPU unusable (CUDA error 999, `NV_ERR_RESET_REQUIRED` in the kernel log).

## Update

1. Set `TALOS_VERSION` and the three `_REF` commits in the `Makefile`. `PKGS_REF` is the commit in that Talos
   release's `PKGS` variable. Set `NVIDIA_VERSION` to the driver that commit builds, and update the `TOOLKIT`
   digest and the driver checksum in the `Dockerfile` to match.
2. Set the new kernel version in `patches/talos.patch`.
3. Run `make`. It stops if a patch no longer applies.
