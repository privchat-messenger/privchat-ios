#!/bin/sh
# Compila las pruebas de la extensión de difusión para el simulador y las corre con `simctl spawn` en el aparato de
# pruebas [UDID] (nunca en los de la persona: se niega con los nombres de fábrica).
#   sh correr.sh <UDID> casos
#   sh correr.sh <UDID> motor <segundos> <A|B>      (deja el flujo H.264 de A en $SALIDA/pantalla-A.h264)
set -e
cd "$(dirname "$0")"
U=$1; shift
NOMBRE=$(xcrun simctl list devices | grep "$U" | sed 's/ (.*//; s/^ *//')
case "$NOMBRE" in
  "iPhone 17 Pro"|"iPhone 17 Pro Max"|"iPhone 15 Pro"|"") echo "me niego: «$NOMBRE» no es un aparato de pruebas"; exit 2;;
esac
SALIDA=${SALIDA:-$HOME/o333-ios/salida}
mkdir -p "$SALIDA"
xcrun -sdk iphonesimulator swiftc -O -target arm64-apple-ios15.0-simulator -module-name PruebaPantalla \
  ../CuentasPantalla.swift ../CodificadorVT.swift ../Escalador.swift ../Motor.swift Prueba.swift \
  -framework VideoToolbox -framework CoreMedia -framework CoreVideo -framework Accelerate -framework QuartzCore \
  -o "$SALIDA/prueba-pantalla"
if [ "$1" = "mac" ]; then
  # La misma prueba como proceso de macOS (Apple Silicon): VideoToolbox con el codificador por hardware, el mismo motor
  # de medios que el iPhone. El simulador lo hace por programa, dentro del proceso, y su memoria no se parece.
  xcrun -sdk macosx swiftc -O -target arm64-apple-macos13 -module-name PruebaPantalla     ../CuentasPantalla.swift ../CodificadorVT.swift ../Escalador.swift ../Motor.swift Prueba.swift     -framework VideoToolbox -framework CoreMedia -framework CoreVideo -framework Accelerate -framework QuartzCore     -o "$SALIDA/prueba-pantalla-mac"
  "$SALIDA/prueba-pantalla-mac" motor "$SALIDA/buzon-mac-$3" "$2" "$3" "$SALIDA/pantalla-mac-$3.h264"
elif [ "$1" = "motor" ]; then
  xcrun simctl spawn "$U" "$SALIDA/prueba-pantalla" motor "$SALIDA/buzon-$3" "$2" "$3" "$SALIDA/pantalla-$3.h264"
else
  xcrun simctl spawn "$U" "$SALIDA/prueba-pantalla" "$@"
fi
