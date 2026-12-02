TARGET := iphone:clang:latest:15.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = EkMediaClickApp
EkMediaClickApp_FILES = Agent.x
EkMediaClickApp_CFLAGS = -fobjc-arc -Wno-error -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-function -Wno-undeclared-selector
EkMediaClickApp_FRAMEWORKS = UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
