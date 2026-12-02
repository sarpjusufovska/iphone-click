TARGET := iphone:clang:latest:15.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = EkMediaClickSB
EkMediaClickSB_FILES = Tweak.x EMCModels.m EMCCore.m EMCSystem.m EMCEngine.m EMCController.m EMCPanel.m
EkMediaClickSB_CFLAGS = -fobjc-arc -Wno-error -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-function -Wno-undeclared-selector
EkMediaClickSB_FRAMEWORKS = UIKit CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk
