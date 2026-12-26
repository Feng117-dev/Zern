#!/bin/bash
set -e
TOOLCHAIN=${TOOLCHAIN:-$HOME/.zern-toolchain}
source "$TOOLCHAIN/env.sh"
cd "$(dirname "$0")"

$CC -target arm64-apple-ios15.0 -isysroot $ZERN_SDK -fobjc-arc -fuse-ld=lld -O2 -Wno-unused-variable \
    main.m ZernCommon.m ZernParser.m ZernIconStore.m ZernLiveLogger.m ZernLiveVC.m \
    ZernLogListVC.m ZernDetailVC.m ZernAboutVC.m ZernFeedbackVC.m ZernNotifier.m \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
    -framework UserNotifications -framework PhotosUI -framework UniformTypeIdentifiers \
    -o Zern

$ZERN_CHAIN/ldid-src/ldid -Sentitlements.plist Zern
cp Zern Payload/Zern.app/Zern
chmod +x Payload/Zern.app/Zern
rm -f Zern.ipa
zip -qr Zern.ipa Payload
echo "OK -> $(pwd)/Zern.ipa"
