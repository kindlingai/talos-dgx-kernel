# Builds Sidero's Talos from source with 64 KiB pages and a patched NVIDIA driver,
# plus the dispram and sparkos-fabric services. Everything else is upstream, at the commits below.

TALOS_VERSION := v1.15.0
TALOS_REF := b56a020b643a687ead2080f28d8eceaf88e34185
EXTENSIONS_REF := 809d6472bb31cc8e1aea7750ba3bdab932c44f36
# The siderolabs/pkgs commit TALOS_VERSION is built from (PKGS in its Makefile).
PKGS_REF := 5d965caf48f547123b3fa4932cd29be6f9aae35b
# The driver version PKGS_REF builds. dispramd only runs on the driver it was built for.
NVIDIA_VERSION := 595.112.13
TOOLKIT := ghcr.io/siderolabs/nvidia-container-toolkit-production:$(NVIDIA_VERSION)@sha256:ca7a5bd23ec5aa965ef4ca616043fa9fa0821c7daa7136a600227a6f89964e50

# Registry the build steps hand images to each other through. Nothing in it is released.
LOCAL_REGISTRY ?= 127.0.0.1:5005

IMAGES := $(LOCAL_REGISTRY)/siderolabs
TAG := $(TALOS_VERSION)-64k
UPSTREAM := PLATFORM=linux/arm64 PROGRESS=plain PUSH=true
DRIVER := nvidia-open-gpu-kernel-modules-production
SERVICES := dispram sparkos-fabric

checkout = git init -q .work/$(1) \
	&& git -C .work/$(1) fetch -q --depth 1 https://github.com/siderolabs/$(1) $(2) \
	&& git -C .work/$(1) checkout -qf $(2) \
	&& git -C .work/$(1) clean -qfdx

.PHONY: installer sources clean

installer: sources
	for service in $(SERVICES); do \
		docker buildx build --progress plain --platform linux/arm64 --push --target $$service --tag $(IMAGES)/$$service:$(TAG) \
			--build-arg NVIDIA_VERSION=$(NVIDIA_VERSION) --build-arg TAG=$(TAG) . || exit 1; \
	done
	$(MAKE) -C .work/pkgs kernel $(DRIVER)-pkg $(UPSTREAM) REGISTRY=$(LOCAL_REGISTRY) TAG=$(TAG)
	$(MAKE) -C .work/extensions docker-$(DRIVER) $(UPSTREAM) TARGET_ARGS="--tag=$(IMAGES)/$(DRIVER):$(TAG) --push" \
		PKGS_PREFIX=$(IMAGES) PKGS=$(TAG) ABBREV_TAG=$(TAG)
	$(MAKE) -C .work/talos installer-base imager $(UPSTREAM) INSTALLER_ARCH=arm64 PKG_KERNEL=$(IMAGES)/kernel:$(TAG) \
		REGISTRY=ghcr.io IMAGE_REGISTRY=$(LOCAL_REGISTRY) TAG=$(TALOS_VERSION) SHA=$(shell echo $(TALOS_REF) | cut -c1-8)
	docker run --rm --pull always --network host -v $(CURDIR)/_out:/out $(IMAGES)/imager:$(TALOS_VERSION) installer --arch arm64 \
		--base-installer-image $(IMAGES)/installer-base:$(TALOS_VERSION) \
		--system-extension-image $(IMAGES)/$(DRIVER):$(TAG) \
		--system-extension-image $(TOOLKIT) \
		$(foreach service,$(SERVICES),--system-extension-image $(IMAGES)/$(service):$(TAG)) \
		--extra-kernel-arg arm64.nobti \
		--extra-kernel-arg pci=pcie_bus_safe

sources: .work/module_signing_key.pem
	$(call checkout,pkgs,$(PKGS_REF))
	$(call checkout,extensions,$(EXTENSIONS_REF))
	$(call checkout,talos,$(TALOS_REF))
	git -C .work/pkgs apply $(CURDIR)/patches/pkgs.patch
	git -C .work/talos apply $(CURDIR)/patches/talos.patch
	cp 64k.config .work/pkgs/kernel/build/
	cp $< .work/pkgs/kernel/build/certs/
	cp -r patches/nvidia .work/pkgs/nvidia-open-gpu-kernel-modules/production/patches

# Talos only loads modules signed with its kernel's key. Upstream generates that key inside the
# kernel build, so a cache eviction between the kernel and driver builds would give them different keys.
.work/module_signing_key.pem:
	mkdir -p .work
	openssl req -new -x509 -nodes -newkey rsa:4096 -sha512 -days 36500 -subj "/CN=talos-dgx-kernel build key" -keyout $@.tmp -out $@.crt
	cat $@.crt >> $@.tmp && rm $@.crt && mv $@.tmp $@

clean:
	rm -rf .work _out
