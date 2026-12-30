#!/bin/zsh
set -e
cd "${0:A:h}"
name=PANAME
id=game.paname.mac
ver=$(<VERSION)
num=${TRIAL:-${ver##*.}}
extra=""
EDITION=${EDITION:-town}
case $EDITION in
    town)
        id=game.paname.town
        ver=${ver%.*}.$num
        extra="<key>PanameTown</key><true/>"
        PLAN=${PLAN:-plans/sixth-1.plan}
        missing=0
        for file in "$PLAN" scans/scans.pack scans/CREDITS.txt; do
            if [[ ! -s $file ]]; then
                print -u2 "Missing $file"
                missing=1
            fi
        done
        if (( missing )); then
            print -u2 "Fetch the district and scans with: zsh tools/get-data.sh"
            exit 1
        fi
        for file in movement/strides.pack movement/CREDITS.txt; do
            if [[ ! -s $file ]]; then
                print -u2 "Missing $file. Restore the movement files from the project."
                exit 1
            fi
        done
        if ! xcrun -f metal >/dev/null 2>&1; then
            print -u2 "Install the Metal compiler in Xcode to build the district."
            exit 1
        fi
        ;;
    small)
        ver=2.2
        num=4
        ;;
    test)
        name="PANAME Test"
        id=game.paname.test
        ver=2.3
        num=${TRIAL:-1}
        extra="<key>PanameTrial</key><true/>"
        ;;
    *)
        print -u2 "Choose EDITION=town, small or test. For an invented town launch small with --town."
        exit 1
        ;;
esac
bd=${PANAME_BUILD:-$PWD/.build}
app=${1:-$PWD/PANAME.app}
tmp=$bd/stage/PANAME.app
res=$tmp/Contents/Resources
mkdir -p "$bd" "${app:h}"
rm -rf "$bd/stage"
mkdir -p "$tmp/Contents/MacOS" "$res"
cp content/shops.txt content/addresses.txt content/tag.png "$res/"
mkdir -p "$res/fronts"
cp content/fronts/*.txt "$res/fronts/"
xcrun swiftc -parse-as-library -D CHECK_SHOPS -module-cache-path "$bd/mc" Sources/ShopWords.swift -o "$bd/check-shops"
"$bd/check-shops" "$res/shops.txt"
zsh tools/compile.sh "$tmp/Contents/MacOS/Paname" "$bd/obj" Sources/*.swift
cat Shaders/*.metal > "$bd/Shaders.metal"
if xcrun -f metal >/dev/null 2>&1; then
    xcrun metal -std=metal3.1 -mmacosx-version-min=14.0 -O2 -o "$res/default.metallib" "$bd/Shaders.metal"
else
    cp "$bd/Shaders.metal" "$res/"
fi
if [[ -f scans/scans.pack ]]; then
    cp scans/scans.pack scans/CREDITS.txt "$res/"
fi
if [[ -f movement/strides.pack ]]; then
    cp movement/strides.pack "$res/"
    cp movement/CREDITS.txt "$res/MOVEMENT-CREDITS.txt"
    {
        print "\nHOW PEOPLE WALK, JOG, START, STOP AND TURN"
        cat movement/CREDITS.txt
    } >> "$res/CREDITS.txt"
fi
# Recordings are welcome but not needed: without them every sound is made in code.
if [[ -s sounds/sounds.pack ]]; then
    if [[ ! -s sounds/SOUND-CREDITS.txt ]]; then
        print -u2 "sounds/sounds.pack has no credits. Make both with: zsh tools/soundpack.sh <folder of recordings>"
        exit 1
    fi
    cp sounds/sounds.pack sounds/SOUND-CREDITS.txt "$res/"
    if [[ $(stat -f %z sounds/sounds.pack) != $(stat -f %z "$res/sounds.pack") ]]; then
        print -u2 "sounds.pack was not copied whole"
        exit 1
    fi
    {
        print "\nRECORDINGS"
        cat sounds/SOUND-CREDITS.txt
    } >> "$res/CREDITS.txt"
else
    print "No sounds/sounds.pack: this build makes every sound in code"
fi
# Record the lengths so the release can spot a truncated pack before loading it.
if [[ $EDITION == town ]]; then
    cp "$PLAN" "$res/town.plan"
    cp tools/MAP-CREDITS.txt "$res/"
    extra+="<key>PanameFiles</key><dict>"
    for file in scans.pack strides.pack town.plan default.metallib shops.txt tag.png; do
        resource="$tmp/Contents/Resources/$file"
        if [[ ! -f $resource ]]; then
            echo "town release needs $file"
            exit 1
        fi
        extra+="<key>$file</key><integer>$(stat -f %z "$resource")</integer>"
    done
    extra+="</dict>"
fi
"$tmp/Contents/MacOS/Paname" --icon "$bd/Paname.iconset"
iconutil -c icns "$bd/Paname.iconset" -o "$tmp/Contents/Resources/Paname.icns"
cat > "$tmp/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$name</string><key>CFBundleDisplayName</key><string>$name</string>$extra
<key>CFBundleIdentifier</key><string>$id</string><key>CFBundleExecutable</key><string>Paname</string>
<key>CFBundleIconFile</key><string>Paname</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$ver</string><key>CFBundleVersion</key><string>$num</string>
<key>CFBundleDevelopmentRegion</key><string>en</string><key>CFBundleLocalizations</key><array><string>en</string><string>fr</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string><key>LSApplicationCategoryType</key><string>public.app-category.action-games</string>
<key>NSHighResolutionCapable</key><true/><key>NSPrincipalClass</key><string>NSApplication</string>
<key>GCSupportsControllerUserInteraction</key><true/>
</dict></plist>
P
codesign --force --sign - "$tmp" 2>/dev/null
if [[ -e "$app" && ! -f "$app/Contents/MacOS/Paname" ]]; then
    print -u2 "Refusing to replace $app. It is not a Paname build."
    exit 1
fi
rm -rf "$app"
mv "$tmp" "$app"
print "Built ${app:A}"
