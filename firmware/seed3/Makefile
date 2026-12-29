# BT-Pedal Seed3 firmware — wraps libDaisy's core/Makefile.
#
#   make              full pedal firmware  -> build/btpedal.bin
#   make BLINK=1      chunk-0 prove-out (audio pass-through + blink) -> build/btpedal-blink.bin
#   make program-dfu  flash over USB DFU (hold BOOT, tap RESET first)
#   make clean
#
# lib/ is populated by ../tools/fetch-libs.sh (gitignored).

LIBDAISY_DIR ?= lib/libDaisy
DAISYSP_DIR  ?= lib/DaisySP
# ReverbSc lives in DaisySP-LGPL (no trailing comment on the next line: make would keep the spaces)
USE_DAISYSP_LGPL = 1

ifeq ($(BLINK),1)
TARGET = btpedal-blink
CPP_SOURCES = src/blink_main.cpp
else
TARGET = btpedal
CPP_SOURCES = \
  src/main.cpp \
  src/hw_controls.cpp \
  src/hw_persist.cpp \
  $(wildcard core/*.cpp) \
  $(wildcard core/ui/*.cpp)
endif

# The core/ tree is also compiled on the host for tests, so it must not include
# libDaisy headers; -Icore keeps its include paths identical in both builds.
C_INCLUDES += -Icore -Isrc

# C++17 for std::array/optional/string_view in core/. libDaisy defaults to gnu++14.
CPP_STANDARD = -std=gnu++17

# Firmware version baked into VER? replies. Bump MAJOR on protocol breaks (see PROTOCOL.md).
C_DEFS += -DBTPEDAL_FW_VERSION=\"0.1.0\"
# Tells core/ it is on the target (SDRAM placement) and enables the USB-serial
# CPU-load log (BTP_DEBUG_LOG=0 to silence).
C_DEFS += -DBTPEDAL_TARGET=1 -DBTP_DEBUG_LOG=$(or $(BTP_DEBUG_LOG),1)

# The full firmware is ~170 KB, more than the 128 KB internal flash, so it is
# built for the Daisy bootloader: the image lives in QSPI and runs from SRAM
# (APP_TYPE=BOOT_SRAM). Flash the bootloader once with `make program-boot`,
# then `make program-dfu` for every firmware update (see README.md). The
# chunk-0 blink fits internal flash and keeps BOOT_NONE.
ifeq ($(BLINK),1)
APP_TYPE ?= BOOT_NONE
else
APP_TYPE ?= BOOT_SRAM
endif
# -Os keeps the SRAM image small; DSP hot loops are tiny and FPU-bound anyway.
OPT ?= -Os

SYSTEM_FILES_DIR = $(LIBDAISY_DIR)/core
include $(SYSTEM_FILES_DIR)/Makefile
