#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

helper="$PWD/Tests/native-smoke/smoke.py"
output="$PWD/work/native-smoke"
lock="$PWD/work/native-smoke.lock"
mkdir -p "$output"
if ! mkdir "$lock" 2>/dev/null; then
  echo "Another native smoke owns $lock" >&2
  exit 1
fi
private=""
device=""
server_pid=""
booted=false

cleanup() {
  local status=$?
  trap - EXIT
  if [[ -n "$device" ]]; then
    if [[ "$booted" == true && ! -f "$output/simulator.png" ]]; then
      python3 "$helper" run 20 xcrun simctl io "$device" screenshot "$output/simulator.png" >> "$output/cleanup.log" 2>&1 || true
    fi
    python3 "$helper" run 30 xcrun simctl shutdown "$device" >> "$output/cleanup.log" 2>&1 || true
    python3 "$helper" run 30 xcrun simctl delete "$device" >> "$output/cleanup.log" 2>&1 || true
  fi
  if [[ -n "$server_pid" ]]; then
    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
  fi
  if [[ -n "$private" ]]; then
    rm -f "$private/ca.cnf" "$private/server.cnf" "$private/ca.key" "$private/ca.pem" "$private/ca.srl" "$private/server.key" "$private/server.csr" "$private/server.pem" "$private/ready.json"
    rmdir "$private" 2>/dev/null || true
  fi
  rmdir "$lock" 2>/dev/null || true
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

private="$(mktemp -d "${TMPDIR:-/tmp}/tiki-native-smoke.XXXXXX")"
cat > "$private/ca.cnf" <<'EOF'
[req]
distinguished_name=dn
x509_extensions=ca
prompt=no
[dn]
CN=Tiki disposable simulator smoke CA
[ca]
basicConstraints=critical,CA:TRUE
keyUsage=critical,keyCertSign,cRLSign
subjectKeyIdentifier=hash
EOF
cat > "$private/server.cnf" <<'EOF'
[req]
distinguished_name=dn
prompt=no
[dn]
CN=localhost
[server]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:localhost,IP:127.0.0.1
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 1 -config "$private/ca.cnf" -keyout "$private/ca.key" -out "$private/ca.pem" > "$output/certificates.log" 2>&1
/usr/bin/openssl req -new -newkey rsa:2048 -nodes -sha256 -config "$private/server.cnf" -keyout "$private/server.key" -out "$private/server.csr" >> "$output/certificates.log" 2>&1
/usr/bin/openssl x509 -req -in "$private/server.csr" -CA "$private/ca.pem" -CAkey "$private/ca.key" -CAcreateserial -days 1 -sha256 -extfile "$private/server.cnf" -extensions server -out "$private/server.pem" >> "$output/certificates.log" 2>&1
python3 -u "$helper" serve --certificate "$private/server.pem" --key "$private/server.key" --output "$output" --ready "$private/ready.json" > "$output/server.log" 2>&1 &
server_pid=$!
ready="$(python3 "$helper" wait-ready --ready "$private/ready.json")"
read -r port run_id <<< "$ready"

xcrun simctl list runtimes -j > "$output/runtimes.json"
xcrun simctl list devicetypes -j > "$output/device-types.json"
runtime="$(python3 "$helper" runtime < "$output/runtimes.json")"
device_type="$(python3 "$helper" device-type < "$output/device-types.json")"
device="$(python3 "$helper" run 30 xcrun simctl create "Tiki Music smoke $run_id" "$device_type" "$runtime")"
if [[ ! "$device" =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]]; then
  device=""
  echo "Simulator creation did not return an owned device UUID" >&2
  exit 1
fi
printf '%s\n' "Device $device" "Runtime $runtime" > "$output/device.txt"
echo "Booting disposable iPhone 16 Plus"
python3 "$helper" run 180 xcrun simctl bootstatus "$device" -b > "$output/boot.log" 2>&1
booted=true
python3 "$helper" run 30 xcrun simctl keychain "$device" add-root-cert "$private/ca.pem" > "$output/trust.log" 2>&1

echo "Building actual iOS Simulator application"
python3 "$helper" run 480 xcodebuild -project TikiMusic.xcodeproj -scheme TikiMusic -configuration Debug -sdk iphonesimulator -destination "id=$device" -derivedDataPath work/native-smoke-simulator-derived CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build > "$output/build.log" 2>&1
app="$PWD/work/native-smoke-simulator-derived/Build/Products/Debug-iphonesimulator/TikiMusic.app"
test -d "$app"
/usr/bin/plutil -replace TikiServerURL -string "https://localhost:$port" "$app/Info.plist"
/usr/bin/codesign --force --deep --sign - "$app" > "$output/sign.log" 2>&1
python3 "$helper" run 60 xcrun simctl install "$device" "$app" > "$output/install.log" 2>&1
python3 "$helper" run 30 xcrun simctl launch --terminate-running-process "$device" org.tiki.music.nativeapp > "$output/launch.log" 2>&1
python3 "$helper" wait-metrics --output "$output" --run-id "$run_id" --timeout 45 > "$output/result.log" 2>&1
python3 "$helper" run 20 xcrun simctl io "$device" screenshot "$output/simulator.png" > "$output/screenshot.log" 2>&1
echo "Native iOS Simulator smoke passed; physical iPhone acceptance remains separate."
