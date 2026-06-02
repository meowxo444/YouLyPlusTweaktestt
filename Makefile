TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
INSTALL_TARGET_PROCESSES = TIDAL

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = YouLyPlusTIDAL

YouLyPlusTIDAL_FILES = Tweak.xm YouLyPlusManager.m YouLyPlusOverlayViewController.m
YouLyPlusTIDAL_CFLAGS = -fobjc-arc
YouLyPlusTIDAL_FRAMEWORKS = UIKit Foundation AVFoundation MediaPlayer

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 TIDAL || true"