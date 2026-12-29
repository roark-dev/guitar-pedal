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
USE_DAISYSP_LGPL = 1          # ReverbSc lives in DaisySP-LGPL

ifeq ($(BLINK),1)
TARGET = btpedal-blink
CPP_SOURCES = src/blink_main.cpp
else
TARGET = btpedal
CPP_SOURCES = \
  src/main.cpp \
  src/hw_controls.cpp \
  src/hw_persist.cpp \
  $(wildcard core/*.cpp)
endif

# The core/ tree is also compiled on the host for tests, so it must not include
# libDaisy headers; -Icore keeps its include paths identical in both builds.
C_INCLUDES += -Icore -Isrc

# C++17 for std::array/optional/string_view in core/. libDaisy defaults to gnu++14.
CPP_STANDARD = -std=gnu++17

# Firmware version baked into VER? replies. Bump MAJOR on protocol breaks (see PROTOCOL.md).
C_DEFS += -DBTPEDAL_FW_VERSION=\"0.1.0\"

# Default (no bootloader) build: flashes to internal flash at 0x08000000 via DFU.
APP_TYPE ?= BOOT_NONE

SYSTEM_FILES_DIR = $(LIBDAISY_DIR)/core
include $(SYSTEM_FILES_DIR)/Makefile
