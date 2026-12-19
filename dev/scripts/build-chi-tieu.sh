#!/bin/bash
# Build app Chi Tiêu trên Mac. Chạy:
#   bash <(curl -fsSL https://raw.githubusercontent.com/tiykuma/actuali/main/dev/scripts/build-chi-tieu.sh)
# Thêm --watch ở cuối để tự build lại mỗi khi có code mới (Ctrl + C để dừng).
# --setup-sign "<thư mục có cert.p12 và cert.mobileprovision>": cài chứng chỉ, làm một lần.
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
PROFILE="$DIR/signing/profile.mobileprovision"

sign() {
  local app plist=signing/profile.plist entitlements=signing/entitlements.plist identity
  rm -rf Signed
  mkdir Signed
  cp -R Payload Signed/
  app=$(echo Signed/Payload/*.app)
  security cms -D -i "$PROFILE" > "$plist" || return 1
  plutil -extract Entitlements xml1 -o "$entitlements" "$plist" || return 1
  identity=$(plutil -extract DeveloperCertificates.0 raw "$plist" | base64 -D | shasum | cut -d' ' -f1) || return 1
  cp "$PROFILE" "$app/embedded.mobileprovision"
  xattr -cr "$app"
  # Ký từ trong ra ngoài. App dùng nguyên bộ quyền của profile, như Ksign.
  if [ -d "$app/Frameworks" ]; then
    find "$app/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -print0 \
      | xargs -0 -n1 codesign -f -s "$identity" || return 1
  fi
  codesign -f -s "$identity" --entitlements "$entitlements" "$app" || return 1
  codesign --verify --deep --strict "$app" || return 1
  rm -f ChiTieu-signed.ipa
  (cd Signed && zip -qry ../ChiTieu-signed.ipa Payload)
}

if [ "${1:-}" = --setup-sign ]; then
  [ -f "$2/cert.p12" ] && [ -f "$2/cert.mobileprovision" ] || { echo "Không thấy cert.p12 và cert.mobileprovision trong: $2"; exit 1; }
  KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
  CERT_DIR=$2
  SHA=$(security cms -D -i "$2/cert.mobileprovision" | plutil -extract DeveloperCertificates.0 raw - | base64 -D | shasum | cut -d' ' -f1)
  import_p12() {
    security import "$CERT_DIR/cert.p12" -k "$KEYCHAIN" -P "$1" -T /usr/bin/codesign >/dev/null 2>&1 || true
    # Hỏi Keychain chứ không tin mã lỗi: cài lại lần hai cũng bị báo lỗi.
    security find-identity -p codesigning "$KEYCHAIN" | grep -qi "$SHA"
  }
  # Mật khẩu đọc thẳng từ pass.txt đi kèm chứng chỉ, không in ra và không lưu chỗ khác.
  # File có thể chỉ có mật khẩu, hoặc kèm nhãn kiểu "Pass: abc".
  TEXT=$(tr -d '\000\r\377\376' < "$2/pass.txt" 2>/dev/null | grep -v '^[[:space:]]*$' | tail -1) || TEXT=""
  LAST_WORD=${TEXT##*[[:space:]:=]}
  if ! { [ -n "$TEXT" ] && { import_p12 "$TEXT" || import_p12 "$LAST_WORD"; }; }; then
    read -rsp "Không dùng được pass.txt. Gõ mật khẩu của cert.p12 (không hiện khi gõ): " TEXT
    echo
    import_p12 "$TEXT" || { echo "Chưa cài được, thường là do sai mật khẩu. Chạy lại lệnh này để thử lại."; exit 1; }
  fi
  unset TEXT LAST_WORD
  # Chứng chỉ trung gian của Apple; thiếu nó thì codesign không nhận chứng chỉ trên.
  curl -fsSL https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer -o wwdr.cer
  security import wwdr.cer -k "$KEYCHAIN" 2>/dev/null || true
  rm -f wwdr.cer
  mkdir -p signing
  chmod 700 signing
  cp "$2/cert.mobileprovision" "$PROFILE"
  echo "Đã cài chứng chỉ. Từ giờ build xong sẽ tự ký."
  if [ -d Payload ]; then
    echo "Đang ký bản đã build sẵn. Nếu máy hỏi, nhập mật khẩu Mac rồi bấm Always Allow."
    sign && open -R ChiTieu-signed.ipa && echo "Đã ký: $DIR/ChiTieu-signed.ipa"
  fi
  exit 0
fi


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
        osascript -e 'display notification "File IPA đã sẵn sàng trong ChiTieuBuild" with title "Build xong"' || true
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
if [ ! -f "$PROFILE" ]; then
  echo "Chưa cài chứng chỉ nên chưa ký (xem --setup-sign)."
  open -R ChiTieu-unsigned.ipa
elif sign 2>&1 | tee sign.log; then
  echo "Đã ký: $DIR/ChiTieu-signed.ipa"
  open -R ChiTieu-signed.ipa
else
  echo "Ký lỗi, bản chưa ký vẫn dùng được. Chi tiết: $DIR/sign.log"
fi

# Test trên iPhone giả lập, chỉ khi commit ghi [mac test]. Dùng dữ liệu mẫu;
# lỗi test không làm hỏng bản IPA vừa ra.
if git -C src log -1 --format=%s | grep -qF '[mac test]'; then
  xcrun simctl list devices available > simulators.txt 2>&1 || true
  SIM=$(grep -E '^ +iPhone' simulators.txt | head -1 | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}' || true)
  if [ -z "$SIM" ]; then
    echo "NO_SIMULATOR" > test-status.txt
    echo "Xcode chưa có iPhone giả lập nên bỏ qua phần test."
  else
    echo "RUNNING $(date '+%H:%M:%S')" > test-status.txt
    echo "Đang test trên iPhone giả lập..."
    run_tests() {
      xcodebuild test -project src/Actuali/Actuali.xcodeproj -scheme Actuali \
        -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "$DIR/derived-test" \
        -parallel-testing-enabled NO -collect-test-diagnostics never \
        -test-timeouts-enabled YES -maximum-test-execution-time-allowance 120 "$@"
    }
    RESULT=OK
    run_tests -only-testing:ActualiUITests/TransactionReviewUITests > ui-test.log 2>&1 || RESULT=FAILED
    run_tests -only-testing:ActualiTests > unit-test.log 2>&1 || RESULT=FAILED
    echo "$RESULT $(git -C src rev-parse HEAD) $(date '+%H:%M:%S')" > test-status.txt
    echo "Test: $RESULT"
  fi
fi
