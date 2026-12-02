# EkMedia Click iOS - iPhone 7 Plus (A10, arm64) / iOS 15.x / palera1n
# Rootless (palera1n varsayilan):  make package FINALPACKAGE=1
# Rootful  (palera1n -f):          make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=
TARGET := iphone:clang:latest:15.0
ARCHS := arm64
THEOS_PACKAGE_SCHEME ?= rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

SUBPROJECTS += EkMediaClickSB EkMediaClickApp
include $(THEOS_MAKE_PATH)/aggregate.mk
