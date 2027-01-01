TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = BatteryWidgetPlusPrefs
BatteryWidgetPlusPrefs_FILES = BWPRootListController.m
# Recent Xcode versions sign the class_ro pointer on arm64e, which crashes on iOS 15.0.
BatteryWidgetPlusPrefs_CFLAGS = -fobjc-arc -fno-ptrauth-objc-class-ro
BatteryWidgetPlusPrefs_FRAMEWORKS = UIKit
BatteryWidgetPlusPrefs_PRIVATE_FRAMEWORKS = Preferences
BatteryWidgetPlusPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
