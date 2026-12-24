#!/bin/sh
# Construye PrivChat.app para el simulador SIN proyecto de Xcode: el framework
# estatico de Kotlin/Native + un main.swift, enlazados con swiftc del SDK del
# simulador. Luego se instala y se lanza en el iPhone 17 Pro del simulador.
set -e
cd "$(dirname "$0")"
export JAVA_HOME=$(ls -d ~/jdk/*/Contents/Home | head -1)
( cd .. && ./gradlew --no-daemon -q :escritorio-app:linkDebugFrameworkIosSimulatorArm64 )
FW=../escritorio-app/build/bin/iosSimulatorArm64/debugFramework
rm -rf PrivChat.app && mkdir -p PrivChat.app
xcrun -sdk iphonesimulator swiftc -target arm64-apple-ios15.0-simulator -F "$FW" -framework PrivChatApp   -framework UIKit -framework Foundation -framework Security -framework CoreFoundation -framework SystemConfiguration   -framework CoreImage -framework CoreGraphics -framework QuartzCore -framework Metal -framework MetalKit -framework CoreText -framework AudioToolbox -framework AVFoundation -framework AVFAudio -framework UserNotifications -framework UniformTypeIdentifiers -framework PhotosUI -framework AVKit -framework CoreMedia -framework CoreVideo -framework VideoToolbox -framework CoreBluetooth -framework VisionKit -framework ReplayKit -framework Accelerate   -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker Entitlements-sim.plist   -lresolv -lc++ -lsqlite3 -liconv main.swift -o PrivChat.app/PrivChat
# Los derechos del simulador (Entitlements-sim.plist) van en la seccion
# __TEXT,__entitlements del binario, que es donde Xcode los pone para el
# simulador: sin application-identifier ni grupo de llavero, el llavero
# contesta -34018. Firmarlos con codesign --entitlements, en cambio, hace que
# SpringBoard se niegue a lanzar la app (probado el 19-09).
cp Info.plist PrivChat.app/Info.plist
# La extensión de difusión (O333, compartir la pantalla en una llamada), en PlugIns: Swift solo, sin el framework de
# Kotlin (no cabría en lo que iOS le deja a una extensión). Sus derechos, como los de la app, en __TEXT,__entitlements.
EXT=PrivChat.app/PlugIns/PrivChatPantalla.appex
mkdir -p "$EXT"
( cd Pantalla && xcrun -sdk iphonesimulator swiftc -O -target arm64-apple-ios15.0-simulator -application-extension     -module-name PrivChatPantalla -parse-as-library CuentasPantalla.swift CodificadorVT.swift Escalador.swift Motor.swift SampleHandler.swift     -framework ReplayKit -framework VideoToolbox -framework CoreMedia -framework CoreVideo -framework Accelerate -framework QuartzCore     -Xlinker -e -Xlinker _NSExtensionMain -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker Entitlements-sim.plist     -o "../$EXT/PrivChatPantalla" )
cp Pantalla/Info.plist "$EXT/Info.plist"
# La extensión de compartir (docs/diseno-diario-notas.md §5.4, «Guardar en Mis notas» desde otras apps): Swift y la
# criptografía de privchat-cripto (cripto/construir-ios.sh), sin el framework de Kotlin, sin base y sin Tor.
EXTC=PrivChat.app/PlugIns/PrivChatCompartir.appex
mkdir -p "$EXTC"
( cd Compartir && xcrun -sdk iphonesimulator swiftc -O -target arm64-apple-ios15.0-simulator -application-extension \
    -module-name PrivChatCompartir -parse-as-library -import-objc-header ../../cripto/privchat_cripto.h \
    Sellado.swift Textos.swift Recogida.swift CompartirController.swift \
    ../../cripto/target/aarch64-apple-ios-sim/release/libprivchat_cripto.a \
    -framework UIKit -framework ImageIO -framework UniformTypeIdentifiers -framework CoreGraphics -framework Security \
    -lc++ -lsqlite3 -liconv -lresolv -Xlinker -dead_strip \
    -Xlinker -e -Xlinker _NSExtensionMain -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker Entitlements-sim.plist \
    -o "../$EXTC/PrivChatCompartir" )
cp Compartir/Info.plist "$EXTC/Info.plist"
# El catálogo de iconos (19-11-2026): el principal y los alternativos del
# «Color del icono» de Apariencia. Sin él, setAlternateIconName no tiene
# ningún icono que poner (en Xcode lo hace el propio proyecto).
xcrun actool Assets.xcassets --compile PrivChat.app --platform iphonesimulator   --minimum-deployment-target 15.0 --target-device iphone --app-icon AppIcon   --alternate-app-icon IconoAzul --alternate-app-icon IconoVioleta --alternate-app-icon IconoRosa --alternate-app-icon IconoAmbar   --output-partial-info-plist /tmp/privchat-iconos.plist > /dev/null
/usr/libexec/PlistBuddy -c "Merge /tmp/privchat-iconos.plist" PrivChat.app/Info.plist
# La versión y la compilación, las mismas que la de Xcode (generar-xcodeproj.py):
# antes el simulador decía «0.1.0» en el User-Agent de Mapas (O38).
VERSION=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' generar-xcodeproj.py)
COMPILACION=$(sed -n 's/^COMPILACION = "\(.*\)"/\1/p' generar-xcodeproj.py)
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $COMPILACION" PrivChat.app/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $COMPILACION" "$EXT/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $COMPILACION" "$EXTC/Info.plist"
# Los puentes incorporados: EL MISMO fichero que reparte el PC (el recurso del
# jar de :escritorio). En iOS se lee del bundle (Plataforma.ios.kt).
cp ../escritorio/src/jvmMain/resources/puentes_incorporados.txt PrivChat.app/ 2>/dev/null ||   cp ../escritorio/src/commonMain/resources/puentes_incorporados.txt PrivChat.app/ 2>/dev/null ||   echo "AVISO: no encuentro puentes_incorporados.txt"
# Los recursos de Compose (cadenas en 4 idiomas, iconos): en Xcode los copia
# embedAndSignAppleFrameworkForXcode; aqui se copian a mano desde donde los
# deja Gradle, en la ruta que la app espera (compose-resources/composeResources/...).
CVR=$(find ../escritorio-app/build -name "strings.commonMain.cvr" -path "*composeResources*" | head -1)
RAIZ=$(dirname "$(dirname "$(dirname "$CVR")")")
rm -rf PrivChat.app/compose-resources && mkdir -p PrivChat.app/compose-resources
mkdir -p PrivChat.app/compose-resources/composeResources
cp -R "$RAIZ/composeResources" PrivChat.app/compose-resources/composeResources/es.secureaudit.privchat.escritorio.app.recursos
echo "recursos: $(find PrivChat.app/compose-resources -type f | wc -l | tr -d " ") ficheros desde $RAIZ"
echo "app: $(du -sh PrivChat.app | cut -f1)"
# capturas.sh solo quiere el .app: sin instalar ni lanzar.
[ -n "$SOLO_CONSTRUIR" ] && exit 0
DEV="iPhone 17 Pro"
xcrun simctl boot "$DEV" 2>/dev/null || true
xcrun simctl install "$DEV" PrivChat.app
xcrun simctl terminate "$DEV" es.secureaudit.privchat 2>/dev/null || true
xcrun simctl launch "$DEV" es.secureaudit.privchat --estrenar --abrir
sleep 8
xcrun simctl io "$DEV" screenshot ~/privchat-sim.png
echo "captura: ~/privchat-sim.png"
