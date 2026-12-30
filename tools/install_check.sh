OLD=com.example.kineo_studio; NEW=com.cutvex.editor.test
put() { adb install "$@" 2>&1 | tail -2 | tr '\n' ' '; }
keep() { adb shell "mkdir -p /data/data/$1/app_flutter/projects/123 && echo project-of-$1 > /data/data/$1/app_flutter/projects/123/mark"; }
seen() { adb shell "cat /data/data/$1/app_flutter/projects/123/mark"; }
runs() { adb shell am start -W -n $1/com.example.kineo_studio.MainActivity | grep -E "Status|Error"; sleep 45; echo "pid $(adb shell pidof $1)"; adb exec-out screencap -p > $2.png; }
adb root; sleep 5
echo "FOUND 209-32bit: $(put cutvex-209-32bit.apk)"; keep $OLD
echo "FOUND 231-32bit beside it, nothing deleted: $(put cutvex-231-32bit.apk)"; keep $NEW
echo "FOUND 232-32bit over 231: $(put -r cutvex-232-32bit.apk)"
echo "FOUND installed: $(adb shell pm list packages --show-versioncode | grep -E "$OLD|$NEW" | tr '\n' ' ')"
echo "FOUND project in the old app: $(seen $OLD)"; echo "FOUND project in the new app after the update: $(seen $NEW)"
adb shell "chown -R \$(stat -c %u:%g /data/data/$NEW) /data/data/$NEW/app_flutter; restorecon -R /data/data/$NEW; chown -R \$(stat -c %u:%g /data/data/$OLD) /data/data/$OLD/app_flutter; restorecon -R /data/data/$OLD"
echo "FOUND new app starts: $(runs $NEW new | tr '\n' ' ')"; echo "FOUND old app still starts: $(runs $OLD old | tr '\n' ' ')"
echo "FOUND crashes: $(adb logcat -d -b crash | grep -c FATAL)"; adb logcat -d -b crash | head -20
