ARCHS = arm64e
TARGET = iphone:clang:latest:18.0
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AntiNotch
AntiNotch_FILES = AntiNotch.m
AntiNotch_CFLAGS = -fobjc-arc
AntiNotch_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore
AntiNotch_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
