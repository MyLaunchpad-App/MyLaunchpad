export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
cd "$(dirname "$0")" || exit 1
APP="$PWD/build/MyLaunchpad.app"
NEW="$PWD/build/MyLaunchpad.new"
BINS=()
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" || exit 1
: > build.log
for A in arm64 x86_64; do
  echo "正在制作 $A 版本，请等待……"
  if xcrun swift build -c release --arch "$A" >> build.log 2>&1; then
    BINS+=("$(xcrun swift build -c release --arch "$A" --show-bin-path)/MyLaunchpad")
  else
    echo "❌ 制作失败，原因如下："
    grep "error:" build.log | sort -u | head -20
    tail -15 build.log
    exit 1
  fi
done
xcrun lipo -create "${BINS[@]}" -output "$NEW" || exit 1
xcrun strip -S -x "$NEW" || exit 1
pkill -x MyLaunchpad
cp Info.plist "$APP/Contents/Info.plist" || exit 1
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns" || exit 1
touch "$APP"
mv -f "$NEW" "$APP/Contents/MacOS/MyLaunchpad" || exit 1
codesign --force --options runtime --sign - "$APP" || exit 1
codesign --verify --strict "$APP" || exit 1
echo "【支持的芯片】$(xcrun lipo -archs "$APP/Contents/MacOS/MyLaunchpad")"
FOUND=0
for WORD in "$(id -un)" "$HOME" "$(scutil --get LocalHostName 2>/dev/null)" "$(scutil --get ComputerName 2>/dev/null)"; do
  [ -n "$WORD" ] || continue
  if grep -rqaiF -- "$WORD" "$APP"; then FOUND=1; echo "⚠️ 软件里仍有：$WORD"; fi
done
if [ "$FOUND" = 0 ]; then echo "✅ 隐私检查通过：没有用户名、个人文件夹路径和电脑名"; fi
echo "✅ 制作成功：$APP"
open "$APP"
