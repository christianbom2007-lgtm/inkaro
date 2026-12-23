#!/bin/bash
# Startet das Tablet und wartet, bis es bereit ist. Der Emulator bricht auf den
# Rechnern von GitHub hin und wieder weg. Dann beginnt ein Test von vorn:
#   tablet.sh start
#   tablet.sh test google.py
cd "$(dirname "$0")/../.." || exit 1
export PATH="$ANDROID_HOME/platform-tools:$PATH" ANDROID_AVD_HOME="$HOME/.android/avd"
export ADB_BURST_MODE=0 ADB_DELAYED_ACK=0

# Der Emulator stürzt beim Start von Apps manchmal in seiner eigenen
# Grafikausgabe ab, vor allem mit Vulkan. Ohne Vulkan nimmt Android OpenGL.
modes=('-gpu lavapipe' '-gpu swiftshader_indirect -feature -Vulkan' '-gpu swangle_indirect -feature -Vulkan' '-gpu swiftshader_indirect' '-gpu swangle_indirect')
# Der nächste Test beginnt mit dem, was zuletzt gehalten hat.
mode=$(cat /tmp/grafik 2>/dev/null || echo 0)

alive() { pgrep -f 'qemu-system.*tablet' > /dev/null; }

start() {
  adb kill-server; sleep 2
  rm -f "$ANDROID_AVD_HOME"/tablet.avd/*.lock
  nohup "$ANDROID_HOME/emulator/emulator" -avd tablet -no-window -no-audio -no-boot-anim -no-snapshot \
    -camera-back none -camera-front none \
    ${modes[$mode]} -memory 4096 -cores 3 > emulator.log 2>&1 &
  sleep 20
  timeout 120 adb wait-for-device || { tail -40 emulator.log; return 1; }
  for _ in $(seq 120); do
    if [ "$(timeout 10 adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ]; then
      sleep 45
      timeout 20 adb shell 'settings put global window_animation_scale 0; settings put global package_verifier_enable 0; uptime'
      return 0
    fi
    alive || break
    sleep 2
  done
  tail -20 emulator.log
  return 1
}

case "$1" in
  start) start || start ;;
  test)
    for attempt in 1 2 3 4 5; do
      alive || start || continue
      # Reste eines abgebrochenen Versuchs.
      timeout 60 adb uninstall de.inkaro.app > /dev/null 2>&1
      python3 -u "tools/geraetetest/$2"; code=$?
      # 75: Das Tablet ist weg. Alles andere ist ein Ergebnis.
      [ $code = 75 ] || exit $code
      echo "Tablet verloren, Versuch $attempt"
      tail -5 emulator.log; sudo dmesg | grep -iE 'qemu|oom|segfault|killed' | tail -5; free -m | sed -n 2p
      pkill -9 -f 'qemu-system.*tablet'; sleep 3
      # Beim nächsten Mal mit einer anderen Einstellung.
      mode=$(((mode + 1) % 5)); echo $mode > /tmp/grafik
    done
    echo '::error::Der Emulator ist fünfmal abgebrochen'
    exit 75 ;;
esac
