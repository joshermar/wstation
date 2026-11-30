# Invoke Buildroot's Makefile
BR_MAKE := $(MAKE) -C ./buildroot O=$(CURDIR)/output BR2_EXTERNAL=$(CURDIR)/external

.PHONY: all menuconfig savedefconfig busybox-menuconfig clean

all: output/.config
	@test -f ./.env && set -a && . ./.env; \
	$(BR_MAKE)

output/.config: external/configs/wstation_defconfig
	@if [ ! -f ./buildroot/Makefile ]; then \
		git submodule update --init --recursive; \
	fi
	$(BR_MAKE) wstation_defconfig

menuconfig: output/.config
	$(BR_MAKE) menuconfig

busybox-menuconfig: output/.config
	$(BR_MAKE) busybox-menuconfig

savedefconfig: output/.config
	$(BR_MAKE) savedefconfig

clean:
	rm -rf output
