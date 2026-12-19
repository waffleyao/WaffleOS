ARCH := x86_64
GNU_EFI_DIR := gnu-efi
BUILD_DIR := build
GNU_EFI_BUILD := $(BUILD_DIR)/gnu-efi/$(ARCH)
GNU_EFI_TOPDIR := $(abspath $(GNU_EFI_DIR))
GNU_EFI_OBJDIR := $(abspath $(GNU_EFI_BUILD))

CC := gcc
LD := ld
OBJCOPY := objcopy
MKFS := mkfs.fat
MCOPY := mcopy
QEMU := qemu-system-x86_64
CLANG_FORMAT := clang-format

EFI_CFLAGS := -I$(GNU_EFI_DIR)/inc \
	-I$(GNU_EFI_DIR)/inc/$(ARCH) \
	-DGNU_EFI_USE_MS_ABI \
	-fpic -fshort-wchar -fno-stack-protector -fno-strict-aliasing \
	-ffreestanding -fno-merge-all-constants -mno-red-zone \
	-maccumulate-outgoing-args -Wall -Wextra -Werror -O2
EFI_LDFLAGS := -nostdlib -znocombreloc \
	-T $(GNU_EFI_DIR)/gnuefi/elf_$(ARCH)_efi.lds \
	-shared -Bsymbolic
EFI_LIBS := -L$(GNU_EFI_BUILD)/lib -L$(GNU_EFI_BUILD)/gnuefi \
	-lefi -lgnuefi $(shell $(CC) -print-libgcc-file-name)
EFI_CRT0 := $(GNU_EFI_BUILD)/gnuefi/crt0-efi-$(ARCH).o

BOOT_EFI := $(BUILD_DIR)/BOOTX64.EFI
BOOT_SO := $(BUILD_DIR)/boot.so
BOOT_OBJ := $(BUILD_DIR)/boot.o
IMAGE := $(BUILD_DIR)/waffleos.img
IMAGE_BLOCKS := 16384

FORMAT_SOURCES := $(shell find . \
	-path './gnu-efi' -prune -o \
	-type f \( -name '*.c' -o -name '*.cc' -o -name '*.cpp' \
		-o -name '*.h' -o -name '*.hh' -o -name '*.hpp' \) -print)

OVMF_CODE ?= $(firstword $(wildcard \
	/usr/share/OVMF/OVMF_CODE.fd \
	/usr/share/OVMF/OVMF_CODE.4m.fd \
	/usr/share/edk2/ovmf/OVMF_CODE.fd \
	/usr/share/edk2/ovmf/OVMF_CODE.4m.fd \
	/usr/share/edk2/x64/OVMF_CODE.fd \
	/usr/share/edk2/x64/OVMF_CODE.4m.fd))
OVMF_VARS ?= $(firstword $(wildcard \
	/usr/share/OVMF/OVMF_VARS.fd \
	/usr/share/OVMF/OVMF_VARS.4m.fd \
	/usr/share/OVMF/x64/OVMF_VARS.fd \
	/usr/share/OVMF/x64/OVMF_VARS.4m.fd \
	/usr/share/edk2/x64/OVMF_VARS.fd \
	/usr/share/edk2/x64/OVMF_VARS.4m.fd))

.PHONY: all efi gnu-efi image format run clean

all: format $(IMAGE)

efi: format $(BOOT_EFI)

image: $(IMAGE)

fmt:
	@printf '  FORMAT   sources\n'
	@$(CLANG_FORMAT) -i $(FORMAT_SOURCES)

gnu-efi:
	@printf '  BUILD    gnu-efi\n'
	@mkdir -p $(GNU_EFI_BUILD)
	@$(MAKE) -C $(GNU_EFI_DIR) ARCH=$(ARCH) TOPDIR=$(GNU_EFI_TOPDIR) \
		OBJDIR=$(GNU_EFI_OBJDIR) lib gnuefi >/dev/null

$(BOOT_OBJ): boot.c gnu-efi
	@printf '  CC       %s\n' '$@'
	@mkdir -p $(BUILD_DIR)
	@$(CC) $(EFI_CFLAGS) -c $< -o $@

$(BOOT_SO): $(BOOT_OBJ) gnu-efi
	@printf '  LD       %s\n' '$@'
	@$(LD) $(EFI_LDFLAGS) $(EFI_CRT0) $(BOOT_OBJ) $(EFI_LIBS) -o $@

$(BOOT_EFI): $(BOOT_SO)
	@printf '  OBJCOPY  %s\n' '$@'
	@$(OBJCOPY) -j .text -j .sdata -j .data -j .dynamic -j .rodata \
		-j .rel -j .rela -j .rel.* -j .rela.* -j .reloc \
		-O efi-app-$(ARCH) $< $@

$(IMAGE): $(BOOT_EFI)
	@printf '  IMAGE    %s\n' '$@'
	@rm -f $@
	@$(MKFS) -C $@ -F 12 $(IMAGE_BLOCKS) >/dev/null
	@mmd -i $@ ::/EFI
	@mmd -i $@ ::/EFI/BOOT
	@$(MCOPY) -i $@ $(BOOT_EFI) ::/EFI/BOOT/BOOTX64.EFI

run: $(IMAGE)
ifeq ($(OVMF_CODE),)
	$(error OVMF_CODE.fd was not found; pass OVMF_CODE=/path/to/OVMF_CODE.fd)
endif
ifeq ($(OVMF_VARS),)
	$(error OVMF_VARS.fd was not found; pass OVMF_VARS=/path/to/OVMF_VARS.fd)
endif
	@printf '  RUN      QEMU\n'
	@vars=$$(mktemp); cp $(OVMF_VARS) $$vars; trap 'rm -f "$$vars"' EXIT; \
	$(QEMU) -drive format=raw,file=$(IMAGE) \
		-drive if=pflash,format=raw,readonly=on,file=$(OVMF_CODE) \
		-drive if=pflash,format=raw,file=$$vars

clean:
	@printf '  CLEAN    build\n'
	@rm -rf $(BUILD_DIR)
