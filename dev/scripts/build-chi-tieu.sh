#!/bin/bash
# Build app Chi Tiêu trên Mac. Chạy:
#   bash <(curl -fsSL https://raw.githubusercontent.com/tiykuma/actuali/main/dev/scripts/build-chi-tieu.sh)
# Thêm --watch ở cuối để tự build lại mỗi khi có code mới (Ctrl + C để dừng).
# Mọi thứ nằm trong ~/ChiTieuBuild, xóa thư mục đó là sạch.
set -eo pipefail

BUNDLE_ID=personal.actuali.vi
DISPLAY_NAME="Chi Tiêu"
DIR="$HOME/ChiTieuBuild"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

[ -d "$DEVELOPER_DIR" ] || { echo "Chưa có Xcode trong Applications."; exit 1; }
if ! xcodebuild -checkFirstLaunchStatus 2>/dev/null; then
  echo "Xcode cần thiết lập lần đầu. Nhập mật khẩu máy Mac; Xcode có thể hỏi điều khoản của Apple."
  sudo DEVELOPER_DIR="$DEVELOPER_DIR" xcodebuild -license
  sudo DEVELOPER_DIR="$DEVELOPER_DIR" xcodebuild -runFirstLaunch
fi

mkdir -p "$DIR"
cd "$DIR"

if [ "${1:-}" = --watch ]; then
  REPO=https://github.com/tiykuma/actuali.git
  [ -d src/.git ] || git clone -q "$REPO" src
  # Máy ngủ thì không build được.
  caffeinate -i -w $$ &
  LAST=""
  echo "Đang chờ code mới. Cứ để cửa sổ này mở."
  while true; do
    NEW=$(git ls-remote "$REPO" refs/heads/main 2>/dev/null | cut -f1) || NEW=""
    if [ -n "$NEW" ] && [ "$NEW" != "$LAST" ] && git -C src fetch -q origin main; then
      LAST=$NEW
      echo "BUILDING $NEW $(date '+%H:%M:%S')" > status.txt
      # Chạy bản script của chính commit đó, phòng khi script cũng đổi.
      if git -C src show "$NEW:dev/scripts/build-chi-tieu.sh" > run.sh && bash run.sh; then
        echo "OK $NEW $(date '+%H:%M:%S')" > status.txt
        osascript -e 'display notification "ChiTieu-unsigned.ipa đã sẵn sàng" with title "Build xong"' || true
      else
        echo "FAILED $NEW $(date '+%H:%M:%S')" > status.txt
        osascript -e 'display notification "Claude đọc được log, cứ nhắn Claude" with title "Build lỗi"' || true
      fi
      echo "Đang chờ code mới..."
    fi
    sleep 20
  done
fi

if [ -d src/.git ]; then
  git -C src fetch -q origin main
  git -C src reset -q --hard origin/main
else
  git clone -q https://github.com/tiykuma/actuali.git src
fi
echo "Mã nguồn: $(git -C src log --oneline -1)"

cd src
PROJECT=Actuali/Actuali.xcodeproj/project.pbxproj
sed -i '' "s/PRODUCT_BUNDLE_IDENTIFIER = com\.mfazz\.ActualiOS/PRODUCT_BUNDLE_IDENTIFIER = $BUNDLE_ID/; s/group\.com\.mfazz\.ActualiOS/group.$BUNDLE_ID/; s/INFOPLIST_KEY_CFBundleDisplayName = Actuali;/INFOPLIST_KEY_CFBundleDisplayName = \"$DISPLAY_NAME\";/" "$PROJECT"

SIRI_FLAG=""
SDK=$(xcrun --sdk iphoneos --show-sdk-version)
if [ "$(printf '27.3\n%s\n' "$SDK" | sort -V | head -1)" = 27.3 ]; then
  SIRI_FLAG=SIRI_AI_PREVIEW
else
  echo "SDK iOS $SDK: bản này sẽ không có Siri AI (cần 27.3)."
fi

LOG="$DIR/build.log"
build() {
  xcodebuild build -project Actuali/Actuali.xcodeproj -scheme Actuali \
    -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
    -derivedDataPath "$DIR/derived" CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO \
    SWIFT_ACTIVE_COMPILATION_CONDITIONS="\$(inherited) $SIRI_FLAG" > "$LOG" 2>&1
}

echo "Đang build, lần đầu sẽ lâu..."
if ! build; then
  if grep -qE "is not installed|Unable to find a destination" "$LOG"; then
    echo "Xcode thiếu bộ iOS, đang tải thêm (vài GB)..."
    xcodebuild -downloadPlatform iOS
    build || { grep -E "error:" "$LOG" | head -20; echo "Build lỗi. Gửi file $LOG cho Claude."; exit 1; }
  else
    grep -E "error:" "$LOG" | head -20
    echo "Build lỗi. Gửi file $LOG cho Claude."
    exit 1
  fi
fi

APP=$(find "$DIR/derived/Build/Products/Release-iphoneos" -maxdepth 1 -name '*.app' | head -1)
[ -n "$APP" ]
rm -rf "$DIR/Payload"
mkdir "$DIR/Payload"
cp -R "$APP" "$DIR/Payload/"
# Widget cần quyền mà chứng chỉ của bạn không có, để lại thì app không cài được.
rm -rf "$DIR"/Payload/*.app/PlugIns "$DIR"/Payload/*.app/Extensions
cd "$DIR"
rm -f ChiTieu-unsigned.ipa
zip -qry ChiTieu-unsigned.ipa Payload
echo "Xong: $DIR/ChiTieu-unsigned.ipa"
open -R ChiTieu-unsigned.ipa
