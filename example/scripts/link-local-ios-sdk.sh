#!/usr/bin/env bash
# Links a local Upshot.xcframework into the example app, in place of the published Upshot pod.
#
#   example/scripts/link-local-ios-sdk.sh [path/to/Upshot.xcframework]
#
# Default: the InternalProd build in the SDK/iOS/archives folder next to this repo's parent.
# Run it again after rebuilding the framework, then `pod install` in example/ios.
# Output (gitignored): example/ios/LocalPods/{Upshot.xcframework,Upshot.podspec}
set -euo pipefail

EXAMPLE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FRAMEWORK="${1:-$EXAMPLE_DIR/../../../iOS/archives/UpshotFrameworks/InternalProd/Upshot.xcframework}"
if [ ! -f "$FRAMEWORK/Info.plist" ]; then
  echo "Not an xcframework: $FRAMEWORK" >&2
  exit 1
fi

PODS_DIR="$EXAMPLE_DIR/ios/LocalPods"
mkdir -p "$PODS_DIR"
rm -rf "$PODS_DIR/Upshot.framework" "$PODS_DIR/Upshot.xcframework"
cp -R "$FRAMEWORK" "$PODS_DIR/Upshot.xcframework"

# Version 1.7 only satisfies the plugin podspec's pin; the binary is whatever was linked.
cat > "$PODS_DIR/Upshot.podspec" <<'SPEC'
Pod::Spec.new do |s|
  s.name                = "Upshot"
  s.version             = "1.7"
  s.summary             = "Local Upshot iOS SDK (example app only)."
  s.homepage            = "https://upshot.ai"
  s.license             = { :type => "Proprietary" }
  s.author              = "Upshot"
  s.source              = { :path => "." }
  s.platform            = :ios, "15.0"
  s.vendored_frameworks = "Upshot.xcframework"
end
SPEC
echo "Linked $FRAMEWORK -> $PODS_DIR"
