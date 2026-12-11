ARCHS := arm64
TARGET := iphone:clang:16.5:14.0

DEBUG = 0
FINALPACKAGE = 1
FOR_RELEASE = 1

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = BpmEsp

BpmEsp_FILES = \
	src/entry.mm \
	src/api.cpp \
	src/unity.cpp \
	src/esp.mm \
	src/overlay.mm \
	third_party/imgui/imgui.cpp \
	third_party/imgui/imgui_draw.cpp \
	third_party/imgui/imgui_tables.cpp \
	third_party/imgui/imgui_widgets.cpp \
	third_party/imgui/imgui_demo.cpp \
	third_party/imgui/imgui_impl_metal.mm

BpmEsp_CFLAGS = -fobjc-arc -std=c++17 -Ithird_party/imgui -Isrc -Wno-unused-parameter
BpmEsp_CCFLAGS = -std=c++17 -Ithird_party/imgui -Isrc -Wno-unused-parameter
BpmEsp_OBJCCFLAGS = -fobjc-arc -std=c++17 -Ithird_party/imgui -Isrc -Wno-unused-parameter

BpmEsp_FRAMEWORKS = Foundation UIKit Metal MetalKit QuartzCore CoreGraphics
BpmEsp_LIBRARIES = objc
BpmEsp_LDFLAGS = -undefined dynamic_lookup

include $(THEOS_MAKE_PATH)/tweak.mk