#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh universal
version=$(cat VERSION)
package="PulseUpdate-$version-universal.dmg"
app=dist/PulseUpdate.app
for bin in "$app/Contents/MacOS/PulseUpdate" "$app/Contents/Helpers/pulseupdate" dist/pulseupdate; do
  arches=$(lipo -archs "$bin")
  [[ "$arches" == "x86_64 arm64" || "$arches" == "arm64 x86_64" ]]
  echo "$bin $arches"
  codesign --verify --strict "$bin"
  xcrun vtool -show-build "$bin" | awk '/minos/{ if ($2 != "14.0") exit 1; n++ } END{ if(n!=2) exit 1 }'
done
stage=$(mktemp -d "$PWD/.build/disk.XXXXXXXX")
mkdir "$stage/PulseUpdate"
ditto "$app" "$stage/PulseUpdate/PulseUpdate.app"
ln -s /Applications "$stage/PulseUpdate/Applications"
hdiutil create -volname "PulseUpdate" -format UDZO -fs HFS+ -srcfolder "$stage/PulseUpdate" "$stage/$package"
hdiutil verify "$stage/$package"
mv "$stage/$package" dist/
(cd dist && shasum -a 256 "$package" > SHA256SUMS.txt && shasum -c SHA256SUMS.txt)
if [[ -n "${RELEASE_REPO:-}" ]]; then
  [[ "$RELEASE_REPO" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]]
  digest=$(awk '{print $1}' dist/SHA256SUMS.txt)
  cat > dist/pulseupdate.rb <<CASK
cask "pulseupdate" do
  version "$version"
  sha256 "$digest"

  url "https://github.com/$RELEASE_REPO/releases/download/v#{version}/PulseUpdate-#{version}-universal.dmg"
  name "PulseUpdate"
  desc "Local macOS release monitor"
  homepage "https://github.com/$RELEASE_REPO"

  depends_on macos: ">= :sonoma"
  app "PulseUpdate.app"
  binary "#{appdir}/PulseUpdate.app/Contents/Helpers/pulseupdate"
end
CASK
fi
echo "dist/$package"
