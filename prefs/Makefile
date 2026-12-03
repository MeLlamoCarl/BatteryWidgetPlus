TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = BatteryWidgetPlusPrefs
BatteryWidgetPlusPrefs_FILES = BWPRootListController.m
BatteryWidgetPlusPrefs_CFLAGS = -fobjc-arc
BatteryWidgetPlusPrefs_FRAMEWORKS = UIKit
BatteryWidgetPlusPrefs_PRIVATE_FRAMEWORKS = Preferences
BatteryWidgetPlusPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
