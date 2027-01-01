# BT-Pedal Seed3 firmware — wraps libDaisy's core/Makefile.
#
#   make              full pedal firmware  -> build/btpedal.bin
#   make BLINK=1      step-0 prove-out (audio pass-through + blink) -> build/btpedal-blink.bin
#   make LADDER=n     bring-up ladder rung n (0..3), internal-flash images:
#                       0 ladder0-rawled.bin  bare-register LED toggle, no libDaisy
#                       1 ladder1-led.bin     hw.Init() + blink, no audio
#                       2 ladder2-usblog.bin  USB log, one line per init step
#                       3 ladder3-audio.bin   = btpedal-blink (see HARDWARE-BRINGUP.md step 0)
#   make program-dfu  flash over USB DFU (hold BOOT, tap RESET first)
#   make clean
#
# lib/ is populated by ../tools/fetch-libs.sh (gitignored).

LIBDAISY_DIR ?= lib/libDaisy
DAISYSP_DIR  ?= lib/DaisySP
# ReverbSc lives in DaisySP-LGPL (no trailing comment on the next line: make would keep the spaces)
USE_DAISYSP_LGPL = 1

ifeq ($(LADDER),0)
TARGET = ladder0-rawled
CPP_SOURCES = src/ladder/ladder0_rawled.cpp
else ifeq ($(LADDER),1)
TARGET = ladder1-led
CPP_SOURCES = src/ladder/ladder1_led.cpp
else ifeq ($(LADDER),2)
TARGET = ladder2-usblog
CPP_SOURCES = src/ladder/ladder2_usblog.cpp
else ifeq ($(LADDER),3)
TARGET = ladder3-audio
CPP_SOURCES = src/ladder/ladder3_audio.cpp
else ifeq ($(BLINK),1)
TARGET = btpedal-blink
CPP_SOURCES = src/ladder/ladder3_audio.cpp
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
# blink and the ladder rungs fit internal flash and keep BOOT_NONE (flashing
# one of them overwrites the bootloader; reinstall it afterwards).
ifneq ($(filter 1,$(BLINK)),)
APP_TYPE ?= BOOT_NONE
else ifneq ($(LADDER),)
APP_TYPE ?= BOOT_NONE
else
APP_TYPE ?= BOOT_SRAM
endif
# -Os keeps the SRAM image small; DSP hot loops are tiny and FPU-bound anyway.
OPT ?= -Os

SYSTEM_FILES_DIR = $(LIBDAISY_DIR)/core
include $(SYSTEM_FILES_DIR)/Makefile
