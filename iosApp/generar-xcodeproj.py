#!/usr/bin/env python3
"""
Genera el proyecto de Xcode de PrivChat para iPhone (docs/diseno-apple.md, B3)
SIN abrir Xcode ni depender de xcodegen: `PrivChat.xcodeproj` (project.pbxproj
y su esquema compartido), el catalogo de recursos con el icono, el manifiesto
de privacidad, el Info.plist de Xcode y las opciones de exportacion.

Se corre desde Windows (o donde sea) y el resultado se copia al Mac, donde
`construir-dispositivo.sh` archiva, exporta y sube a App Store Connect.

Por que a mano: el pbxproj es un formato de texto viejo y estable; escribirlo
con un guion deja el proyecto reproducible y sin nada que Xcode "arregle" por
su cuenta. Las cosas que importan:

- Una fase de guion ANTES de compilar que llama a
  `:escritorio-app:embedAndSignAppleFrameworkForXcode`: el plugin de Kotlin
  compila el framework para el SDK y la configuracion que pide Xcode, lo deja
  en `build/xcode-frameworks/<CONFIGURATION>/<SDK_NAME>` y copia los recursos de
  Compose dentro de la app (`syncComposeResourcesForIos`).
- `ENABLE_USER_SCRIPT_SANDBOXING = NO`, o el guion no puede tocar Gradle.
- Los puentes incorporados (`puentes_incorporados.txt`, EL MISMO fichero que
  reparte el PC) van en la fase de recursos, referenciados por ruta desde
  `escritorio/src/jvmMain/resources`. Hasta la (16) solo los copiaba
  `construir-sim.sh` y el archivo del iPhone salia SIN ellos (fallo 101,
  08-10-2026): `Plataforma.ios.kt` leia el bundle, no lo encontraba y la app
  de la tienda no tenia ningun puente incorporado.
- Firma automatica con el equipo; el certificado y el perfil los crea
  `xcodebuild -allowProvisioningUpdates` con la clave de API de App Store
  Connect (ver construir-dispositivo.sh): no hace falta abrir Xcode ni tener
  el certificado en el llavero del Mac.
"""
import hashlib, os, pathlib

AQUI = pathlib.Path(__file__).resolve().parent
EQUIPO = "YOURTEAMID"
PAQUETE = "es.secureaudit.privchat"
VERSION = "1.7.0"
COMPILACION = "57"
# El perfil de distribucion (App Store), creado por la API con asc.py. Con el
# no hace falta ningun dispositivo registrado ni perfil de desarrollo: el
# archivado de Release firma directamente con Apple Distribution.
PERFIL = "PrivChat App Store"
# La extensión de difusión (O333, compartir la pantalla en una llamada): su identificador, colgado del de la app, y su
# perfil de distribución (lo crea preparar-firma.sh). Comparte con la app el App Group del buzón de los fotogramas.
PAQUETE_PANTALLA = PAQUETE + ".pantalla"
PERFIL_PANTALLA = "PrivChat Pantalla App Store"
FUENTES_PANTALLA = ["CuentasPantalla.swift", "CodificadorVT.swift", "Escalador.swift", "Motor.swift", "SampleHandler.swift"]
# La extensión de compartir (docs/diseno-diario-notas.md §5.4, «Guardar en Mis notas» desde otras apps): Swift y la
# criptografía de privchat-cripto, sin el framework de Kotlin. Su perfil lo crea preparar-firma.sh, como el otro.
PAQUETE_COMPARTIR = PAQUETE + ".compartir"
PERFIL_COMPARTIR = "PrivChat Compartir App Store"
FUENTES_COMPARTIR = ["Sellado.swift", "Textos.swift", "Recogida.swift", "CompartirController.swift"]
FRAMEWORKS_SISTEMA = [
    "UIKit", "Foundation", "Security", "CoreFoundation", "SystemConfiguration", "CoreImage", "CoreGraphics",
    "QuartzCore", "Metal", "MetalKit", "CoreText", "AudioToolbox", "AVFoundation", "AVFAudio", "UserNotifications",
    "UniformTypeIdentifiers", "PhotosUI", "AVKit", "CoreMedia", "CoreVideo", "VideoToolbox", "CoreBluetooth",
    # El escáner de documentos (docs/diseno-escaner-pdf.md §6).
    "VisionKit",
    # La hoja del sistema para compartir la pantalla (RPSystemBroadcastPickerView, O333).
    "ReplayKit",
    # La traducción (docs/diseno-traduccion-chats.md §14, F1): Marian en ARM usa el BLAS y el LAPACK del sistema.
    "Accelerate",
]


def ident(nombre: str) -> str:
    """Un identificador de 24 hex estable por nombre: el pbxproj no cambia entre generaciones."""
    return hashlib.sha1(("privchat-ios:" + nombre).encode()).hexdigest()[:24].upper()


def escribir(ruta: pathlib.Path, texto: str):
    ruta.parent.mkdir(parents=True, exist_ok=True)
    # Bytes y no write_text(newline=...): ese argumento es de Python 3.10 y el
    # python3 del Mac es el 3.9 (29-09: el proyecto no se regeneró y
    # el archivo del iPhone salió con la compilación vieja).
    ruta.write_bytes(texto.replace("\r\n", "\n").encode("utf-8"))
    print("escrito", ruta.relative_to(AQUI))


# ---------------- Info.plist de Xcode ----------------
INFO_PLIST = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleDisplayName</key><string>PrivChat</string>
<key>CFBundleExecutable</key><string>$(EXECUTABLE_NAME)</string>
<key>CFBundleIdentifier</key><string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>$(PRODUCT_NAME)</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$(MARKETING_VERSION)</string>
<key>CFBundleVersion</key><string>$(CURRENT_PROJECT_VERSION)</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>es</string><string>ru</string><string>zh-Hans</string></array>
<key>LSRequiresIPhoneOS</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.social-networking</string>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>UIRequiredDeviceCapabilities</key><array><string>arm64</string></array>
<key>UILaunchScreen</key><dict><key>UIColorName</key><string>Fondo</string></dict>
<key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationPortrait</string></array>
<key>UIRequiresFullScreen</key><true/>
<key>UIUserInterfaceStyle</key><string>Automatic</string>
<key>CADisableMinimumFrameDurationOnPhone</key><true/>
<!-- Las llamadas siguen con PrivChat al fondo (aprobado el 03-12, I2): sin esto, al ir a enseñar otra app mientras se
     comparte la pantalla, iOS suspende PrivChat y se cortan la voz y lo compartido. -->
<key>UIBackgroundModes</key><array><string>audio</string></array>
<!-- Cifrado y exportacion (docs/diseno-apple.md): la app usa cifrado propio
     de extremo a extremo (X25519, ML-KEM, ChaCha20-Poly1305, ML-DSA), asi
     que NO entra en la exencion de "solo HTTPS". La clave
     ITSAppUsesNonExemptEncryption NO se pone a proposito: con ella a true
     Apple exige ademas ITSEncryptionExportComplianceCode, que solo existe
     despues de contestar el cuestionario en App Store Connect (la subida del
     19-09 fallo justo por eso). El flujo es: subir, contestar el cuestionario
     en la ficha de la compilacion (usa cifrado: si; exento: no; algoritmos
     estandar, mercado masivo) y, cuando Apple de el codigo, ponerlo aqui. -->
<!-- Los textos de los permisos se localizan en InfoPlist.xcstrings (en, es, ru, zh-Hans):
     Apple rechazo la 1.0.0 (2) el 26-09-2026 (pauta 4) por ensenarlos en espanol con la app en ingles. -->
<key>NSCameraUsageDescription</key><string>PrivChat uses the camera to read invitation QR codes and to take photos and videos that are sent encrypted.</string>
<key>NSMicrophoneUsageDescription</key><string>PrivChat uses the microphone to record voice notes and videos that are sent encrypted.</string>
<key>NSLocalNetworkUsageDescription</key><string>PrivChat uses the local network only when you turn on In person, to talk to a contact on the same network without internet.</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>PrivChat uses Bluetooth only for In person (talking to a nearby contact without internet) and for the Mesh (connecting to your LoRa radio).</string>
</dict></plist>
"""

# ---------------- Manifiesto de privacidad ----------------
# Lo que la app toca de las "API con motivo obligatorio" de Apple:
#  - NSUserDefaults (el contador de PIN fallidos y su bandera): CA92.1, solo
#    datos propios de la app.
#  - Marcas de tiempo de ficheros (stat en el almacen y los adjuntos): C617.1,
#    ficheros que la propia app creo.
#  - Espacio libre en disco (antes de escribir un adjunto): 7D9E.1.
# No se recoge ningun dato ni se rastrea: PrivChat no tiene servidores.
PRIVACY = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>NSPrivacyTracking</key><false/>
<key>NSPrivacyTrackingDomains</key><array/>
<key>NSPrivacyCollectedDataTypes</key><array/>
<key>NSPrivacyAccessedAPITypes</key><array>
<dict><key>NSPrivacyAccessedAPIType</key><string>NSPrivacyAccessedAPICategoryUserDefaults</string><key>NSPrivacyAccessedAPITypeReasons</key><array><string>CA92.1</string></array></dict>
<dict><key>NSPrivacyAccessedAPIType</key><string>NSPrivacyAccessedAPICategoryFileTimestamp</string><key>NSPrivacyAccessedAPITypeReasons</key><array><string>C617.1</string></array></dict>
<dict><key>NSPrivacyAccessedAPIType</key><string>NSPrivacyAccessedAPICategoryDiskSpace</string><key>NSPrivacyAccessedAPITypeReasons</key><array><string>7D9E.1</string></array></dict>
</array>
</dict></plist>
"""

# ---------------- Catalogo de recursos ----------------
ASSETS_CONTENTS = '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n'
APPICON_CONTENTS = """{
  "images" : [
    { "filename" : "icono-1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
"""
FONDO_CONTENTS = """{
  "colors" : [
    { "color" : { "color-space" : "srgb", "components" : { "alpha" : "1.000", "blue" : "0x11", "green" : "0x0E", "red" : "0x0B" } }, "idiom" : "universal" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
"""

# ---------------- Opciones de exportacion ----------------
EXPORT_OPTIONS = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>signingStyle</key><string>manual</string>
<key>signingCertificate</key><string>Apple Distribution</string>
<key>provisioningProfiles</key><dict><key>{PAQUETE}</key><string>{PERFIL}</string><key>{PAQUETE_PANTALLA}</key><string>{PERFIL_PANTALLA}</string><key>{PAQUETE_COMPARTIR}</key><string>{PERFIL_COMPARTIR}</string></dict>
<key>teamID</key><string>{EQUIPO}</string>
<key>uploadSymbols</key><true/>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
"""

# ---------------- pbxproj ----------------
GUION_GRADLE = (
    # El «build guard» del complemento de Kotlin Multiplatform: cuando es el IDE
    # quien ya ha compilado el framework, la fase de Xcode no vuelve a lanzar Gradle.
    'if [ \\"YES\\" = \\"$OVERRIDE_KOTLIN_BUILD_IDE_SUPPORTED\\" ]; then\\n'
    '  echo \\"Skipping Gradle build task invocation as it has already been run\\"\\n'
    '  exit 0\\n'
    'fi\\n'
    'cd \\"$SRCROOT/..\\"\\n'
    'export JAVA_HOME=$(ls -d ~/jdk/*/Contents/Home 2>/dev/null | head -1)\\n'
    './gradlew :escritorio-app:embedAndSignAppleFrameworkForXcode\\n'
)

LDFLAGS = ", ".join(['"-framework", "PrivChatApp"'] + [f'"-framework", "{f}"' for f in FRAMEWORKS_SISTEMA] + ['"-lresolv"', '"-lc++"', '"-lsqlite3"', '"-liconv"'])


def pbxproj() -> str:
    ids = {n: ident(n) for n in [
        "proyecto", "grupo-raiz", "grupo-app", "grupo-productos", "objetivo", "producto",
        "ref-main", "ref-info", "ref-assets", "ref-privacy", "ref-xcstrings", "ref-puentes",
        "bf-main", "bf-assets", "bf-privacy", "bf-xcstrings", "bf-puentes",
        "fase-guion", "fase-fuentes", "fase-frameworks", "fase-recursos",
        "cfg-proy-debug", "cfg-proy-release", "cfg-obj-debug", "cfg-obj-release",
        "lista-proy", "lista-obj",
        # La extensión de difusión (O333).
        "objetivo-ext", "producto-ext", "grupo-ext", "ref-ext-info", "ref-ext-derechos", "bf-ext-embeber",
        "fase-ext-fuentes", "fase-ext-frameworks", "fase-embeber", "proxy-ext", "dep-ext",
        "cfg-ext-debug", "cfg-ext-release", "lista-ext",
        # La extensión de compartir (diario, §5.4).
        "objetivo-com", "producto-com", "grupo-com", "ref-com-info", "ref-com-derechos", "bf-com-embeber",
        "fase-com-fuentes", "fase-com-frameworks", "proxy-com", "dep-com", "cfg-com-debug", "cfg-com-release", "lista-com",
    ] + [f"ref-ext-{f}" for f in FUENTES_PANTALLA] + [f"bf-ext-{f}" for f in FUENTES_PANTALLA]
      + [f"ref-com-{f}" for f in FUENTES_COMPARTIR] + [f"bf-com-{f}" for f in FUENTES_COMPARTIR]}
    comunes = f"""
				ALWAYS_SEARCH_USER_PATHS = NO;
				ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "IconoAzul IconoVioleta IconoRosa IconoAmbar";
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = "";
				CLANG_ENABLE_MODULES = YES;
				CODE_SIGN_ENTITLEMENTS = "Entitlements.plist";
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = {COMPILACION};
				DEVELOPMENT_TEAM = {EQUIPO};
				ENABLE_USER_SCRIPT_SANDBOXING = NO;
				FRAMEWORK_SEARCH_PATHS = "$(SRCROOT)/../escritorio-app/build/xcode-frameworks/$(CONFIGURATION)/$(SDK_NAME)";
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = "Info-xcode.plist";
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				LD_RUNPATH_SEARCH_PATHS = "$(inherited) @executable_path/Frameworks";
				MARKETING_VERSION = {VERSION};
				OTHER_LDFLAGS = ({LDFLAGS});
				PRODUCT_BUNDLE_IDENTIFIER = {PAQUETE};
				PRODUCT_NAME = PrivChat;
				SDKROOT = iphoneos;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = 1;
"""
    ext = f"""
				APPLICATION_EXTENSION_API_ONLY = YES;
				CLANG_ENABLE_MODULES = YES;
				CODE_SIGN_ENTITLEMENTS = "Pantalla/Entitlements.plist";
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = {COMPILACION};
				DEVELOPMENT_TEAM = {EQUIPO};
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = "Pantalla/Info.plist";
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				LD_RUNPATH_SEARCH_PATHS = "$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks";
				MARKETING_VERSION = {VERSION};
				PRODUCT_BUNDLE_IDENTIFIER = {PAQUETE_PANTALLA};
				PRODUCT_NAME = PrivChatPantalla;
				SDKROOT = iphoneos;
				SKIP_INSTALL = YES;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SWIFT_OPTIMIZATION_LEVEL = "-O";
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = 1;
"""
    # La de compartir: lo mismo, más la cabecera C y la biblioteca estática de privchat-cripto (cripto/construir-ios.sh).
    com = (ext.replace("Pantalla/", "Compartir/").replace(PAQUETE_PANTALLA, PAQUETE_COMPARTIR).replace("PrivChatPantalla", "PrivChatCompartir")
           + """\t\t\t\tDEAD_CODE_STRIPPING = YES;
\t\t\t\tOTHER_LDFLAGS = ("$(PRIVCHAT_CRIPTO)/libprivchat_cripto.a", "-lc++", "-lsqlite3", "-liconv", "-lresolv");
\t\t\t\t"PRIVCHAT_CRIPTO[sdk=iphoneos*]" = "$(SRCROOT)/../cripto/target/aarch64-apple-ios/release";
\t\t\t\t"PRIVCHAT_CRIPTO[sdk=iphonesimulator*]" = "$(SRCROOT)/../cripto/target/aarch64-apple-ios-sim/release";
\t\t\t\tSWIFT_OBJC_BRIDGING_HEADER = "$(SRCROOT)/../cripto/privchat_cripto.h";
""")
    bf_com = "".join(f"\t\t{ids['bf-com-' + f]} /* {f} in Sources */ = {{isa = PBXBuildFile; fileRef = {ids['ref-com-' + f]} /* {f} */; }};\n" for f in FUENTES_COMPARTIR)
    ref_com = "".join(f"\t\t{ids['ref-com-' + f]} /* {f} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {f}; sourceTree = \"<group>\"; }};\n" for f in FUENTES_COMPARTIR)
    hijos_com = "".join(f"\t\t\t\t{ids['ref-com-' + f]} /* {f} */,\n" for f in FUENTES_COMPARTIR)
    fuentes_com = "".join(f"\t\t\t\t{ids['bf-com-' + f]} /* {f} in Sources */,\n" for f in FUENTES_COMPARTIR)
    bf_ext = "".join(f"\t\t{ids['bf-ext-' + f]} /* {f} in Sources */ = {{isa = PBXBuildFile; fileRef = {ids['ref-ext-' + f]} /* {f} */; }};\n" for f in FUENTES_PANTALLA)
    ref_ext = "".join(f"\t\t{ids['ref-ext-' + f]} /* {f} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {f}; sourceTree = \"<group>\"; }};\n" for f in FUENTES_PANTALLA)
    hijos_ext = "".join(f"\t\t\t\t{ids['ref-ext-' + f]} /* {f} */,\n" for f in FUENTES_PANTALLA)
    fuentes_ext = "".join(f"\t\t\t\t{ids['bf-ext-' + f]} /* {f} in Sources */,\n" for f in FUENTES_PANTALLA)
    return f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
		{ids['bf-main']} /* main.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {ids['ref-main']} /* main.swift */; }};
		{ids['bf-assets']} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['ref-assets']} /* Assets.xcassets */; }};
		{ids['bf-privacy']} /* PrivacyInfo.xcprivacy in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['ref-privacy']} /* PrivacyInfo.xcprivacy */; }};
		{ids['bf-xcstrings']} /* InfoPlist.xcstrings in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['ref-xcstrings']} /* InfoPlist.xcstrings */; }};
		{ids['bf-puentes']} /* puentes_incorporados.txt in Resources */ = {{isa = PBXBuildFile; fileRef = {ids['ref-puentes']} /* puentes_incorporados.txt */; }};
		{ids['bf-ext-embeber']} /* PrivChatPantalla.appex in Embed App Extensions */ = {{isa = PBXBuildFile; fileRef = {ids['producto-ext']} /* PrivChatPantalla.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
		{ids['bf-com-embeber']} /* PrivChatCompartir.appex in Embed App Extensions */ = {{isa = PBXBuildFile; fileRef = {ids['producto-com']} /* PrivChatCompartir.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
{bf_ext}{bf_com}/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
		{ids['proxy-ext']} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {ids['proyecto']} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {ids['objetivo-ext']};
			remoteInfo = PrivChatPantalla;
		}};
		{ids['proxy-com']} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {ids['proyecto']} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {ids['objetivo-com']};
			remoteInfo = PrivChatCompartir;
		}};
/* End PBXContainerItemProxy section */

/* Begin PBXCopyFilesBuildPhase section */
		{ids['fase-embeber']} /* Embed App Extensions */ = {{
			isa = PBXCopyFilesBuildPhase;
			buildActionMask = 2147483647;
			dstPath = "";
			dstSubfolderSpec = 13;
			files = (
				{ids['bf-ext-embeber']} /* PrivChatPantalla.appex in Embed App Extensions */,
				{ids['bf-com-embeber']} /* PrivChatCompartir.appex in Embed App Extensions */,
			);
			name = "Embed App Extensions";
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXCopyFilesBuildPhase section */

/* Begin PBXFileReference section */
		{ids['producto']} /* PrivChat.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = PrivChat.app; sourceTree = BUILT_PRODUCTS_DIR; }};
		{ids['ref-main']} /* main.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = main.swift; sourceTree = "<group>"; }};
		{ids['ref-info']} /* Info-xcode.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = "Info-xcode.plist"; sourceTree = "<group>"; }};
		{ids['ref-assets']} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; }};
		{ids['ref-privacy']} /* PrivacyInfo.xcprivacy */ = {{isa = PBXFileReference; lastKnownFileType = text.xml; path = PrivacyInfo.xcprivacy; sourceTree = "<group>"; }};
		{ids['ref-xcstrings']} /* InfoPlist.xcstrings */ = {{isa = PBXFileReference; lastKnownFileType = text.json.xcstrings; path = InfoPlist.xcstrings; sourceTree = "<group>"; }};
		{ids['ref-puentes']} /* puentes_incorporados.txt */ = {{isa = PBXFileReference; lastKnownFileType = text; name = puentes_incorporados.txt; path = "../escritorio/src/jvmMain/resources/puentes_incorporados.txt"; sourceTree = SOURCE_ROOT; }};
		{ids['producto-ext']} /* PrivChatPantalla.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = PrivChatPantalla.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
		{ids['ref-ext-info']} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};
		{ids['ref-ext-derechos']} /* Entitlements.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = Entitlements.plist; sourceTree = "<group>"; }};
		{ids['producto-com']} /* PrivChatCompartir.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = PrivChatCompartir.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
		{ids['ref-com-info']} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};
		{ids['ref-com-derechos']} /* Entitlements.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = Entitlements.plist; sourceTree = "<group>"; }};
{ref_ext}{ref_com}/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		{ids['fase-frameworks']} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['fase-ext-frameworks']} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['fase-com-frameworks']} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{ids['grupo-raiz']} = {{
			isa = PBXGroup;
			children = (
				{ids['grupo-app']} /* PrivChat */,
				{ids['grupo-ext']} /* Pantalla */,
				{ids['grupo-com']} /* Compartir */,
				{ids['grupo-productos']} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{ids['grupo-app']} /* PrivChat */ = {{
			isa = PBXGroup;
			children = (
				{ids['ref-main']} /* main.swift */,
				{ids['ref-info']} /* Info-xcode.plist */,
				{ids['ref-assets']} /* Assets.xcassets */,
				{ids['ref-privacy']} /* PrivacyInfo.xcprivacy */,
				{ids['ref-xcstrings']} /* InfoPlist.xcstrings */,
				{ids['ref-puentes']} /* puentes_incorporados.txt */,
			);
			name = PrivChat;
			sourceTree = "<group>";
		}};
		{ids['grupo-productos']} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{ids['producto']} /* PrivChat.app */,
				{ids['producto-ext']} /* PrivChatPantalla.appex */,
				{ids['producto-com']} /* PrivChatCompartir.appex */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
		{ids['grupo-ext']} /* Pantalla */ = {{
			isa = PBXGroup;
			children = (
{hijos_ext}				{ids['ref-ext-info']} /* Info.plist */,
				{ids['ref-ext-derechos']} /* Entitlements.plist */,
			);
			path = Pantalla;
			sourceTree = "<group>";
		}};
		{ids['grupo-com']} /* Compartir */ = {{
			isa = PBXGroup;
			children = (
{hijos_com}				{ids['ref-com-info']} /* Info.plist */,
				{ids['ref-com-derechos']} /* Entitlements.plist */,
			);
			path = Compartir;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{ids['objetivo']} /* PrivChat */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {ids['lista-obj']} /* Build configuration list for PBXNativeTarget "PrivChat" */;
			buildPhases = (
				{ids['fase-guion']} /* Kotlin (Gradle) */,
				{ids['fase-fuentes']} /* Sources */,
				{ids['fase-frameworks']} /* Frameworks */,
				{ids['fase-recursos']} /* Resources */,
				{ids['fase-embeber']} /* Embed App Extensions */,
			);
			buildRules = (
			);
			dependencies = (
				{ids['dep-ext']} /* PBXTargetDependency */,
				{ids['dep-com']} /* PBXTargetDependency */,
			);
			name = PrivChat;
			productName = PrivChat;
			productReference = {ids['producto']} /* PrivChat.app */;
			productType = "com.apple.product-type.application";
		}};
		{ids['objetivo-ext']} /* PrivChatPantalla */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {ids['lista-ext']} /* Build configuration list for PBXNativeTarget "PrivChatPantalla" */;
			buildPhases = (
				{ids['fase-ext-fuentes']} /* Sources */,
				{ids['fase-ext-frameworks']} /* Frameworks */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = PrivChatPantalla;
			productName = PrivChatPantalla;
			productReference = {ids['producto-ext']} /* PrivChatPantalla.appex */;
			productType = "com.apple.product-type.app-extension";
		}};
		{ids['objetivo-com']} /* PrivChatCompartir */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {ids['lista-com']} /* Build configuration list for PBXNativeTarget "PrivChatCompartir" */;
			buildPhases = (
				{ids['fase-com-fuentes']} /* Sources */,
				{ids['fase-com-frameworks']} /* Frameworks */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = PrivChatCompartir;
			productName = PrivChatCompartir;
			productReference = {ids['producto-com']} /* PrivChatCompartir.appex */;
			productType = "com.apple.product-type.app-extension";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{ids['proyecto']} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1500;
				LastUpgradeCheck = 1500;
				TargetAttributes = {{
					{ids['objetivo']} = {{
						CreatedOnToolsVersion = 15.0;
					}};
					{ids['objetivo-ext']} = {{
						CreatedOnToolsVersion = 15.0;
					}};
					{ids['objetivo-com']} = {{
						CreatedOnToolsVersion = 15.0;
					}};
				}};
			}};
			buildConfigurationList = {ids['lista-proy']} /* Build configuration list for PBXProject "PrivChat" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				es,
				ru,
				"zh-Hans",
				Base,
			);
			mainGroup = {ids['grupo-raiz']};
			productRefGroup = {ids['grupo-productos']} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{ids['objetivo']} /* PrivChat */,
				{ids['objetivo-ext']} /* PrivChatPantalla */,
				{ids['objetivo-com']} /* PrivChatCompartir */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{ids['fase-recursos']} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{ids['bf-assets']} /* Assets.xcassets in Resources */,
				{ids['bf-privacy']} /* PrivacyInfo.xcprivacy in Resources */,
				{ids['bf-xcstrings']} /* InfoPlist.xcstrings in Resources */,
				{ids['bf-puentes']} /* puentes_incorporados.txt in Resources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXShellScriptBuildPhase section */
		{ids['fase-guion']} /* Kotlin (Gradle) */ = {{
			isa = PBXShellScriptBuildPhase;
			alwaysOutOfDate = 1;
			buildActionMask = 2147483647;
			files = (
			);
			inputFileListPaths = (
			);
			inputPaths = (
			);
			name = "Kotlin (Gradle)";
			outputFileListPaths = (
			);
			outputPaths = (
			);
			runOnlyForDeploymentPostprocessing = 0;
			shellPath = /bin/sh;
			shellScript = "{GUION_GRADLE}";
		}};
/* End PBXShellScriptBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{ids['fase-fuentes']} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{ids['bf-main']} /* main.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['fase-ext-fuentes']} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{fuentes_ext}			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['fase-com-fuentes']} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{fuentes_com}			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
		{ids['dep-ext']} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {ids['objetivo-ext']} /* PrivChatPantalla */;
			targetProxy = {ids['proxy-ext']} /* PBXContainerItemProxy */;
		}};
		{ids['dep-com']} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {ids['objetivo-com']} /* PrivChatCompartir */;
			targetProxy = {ids['proxy-com']} /* PBXContainerItemProxy */;
		}};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
		{ids['cfg-proy-debug']} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				CLANG_ANALYZER_NONNULL = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_TESTABILITY = YES;
				GCC_OPTIMIZATION_LEVEL = 0;
				GCC_PREPROCESSOR_DEFINITIONS = (
					"DEBUG=1",
					"$(inherited)",
				);
				ONLY_ACTIVE_ARCH = YES;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
			}};
			name = Debug;
		}};
		{ids['cfg-proy-release']} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				CLANG_ANALYZER_NONNULL = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				ENABLE_NS_ASSERTIONS = NO;
				SWIFT_COMPILATION_MODE = wholemodule;
				SWIFT_OPTIMIZATION_LEVEL = "-O";
				VALIDATE_PRODUCT = YES;
			}};
			name = Release;
		}};
		{ids['cfg-obj-debug']} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{{comunes}			}};
			name = Debug;
		}};
		{ids['cfg-obj-release']} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{{comunes}				CODE_SIGN_IDENTITY = "Apple Distribution";
				CODE_SIGN_STYLE = Manual;
				PROVISIONING_PROFILE_SPECIFIER = "{PERFIL}";
			}};
			name = Release;
		}};
		{ids['cfg-ext-debug']} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{{ext}			}};
			name = Debug;
		}};
		{ids['cfg-ext-release']} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{{ext}				CODE_SIGN_IDENTITY = "Apple Distribution";
				CODE_SIGN_STYLE = Manual;
				PROVISIONING_PROFILE_SPECIFIER = "{PERFIL_PANTALLA}";
			}};
			name = Release;
		}};
		{ids['cfg-com-debug']} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{{com}			}};
			name = Debug;
		}};
		{ids['cfg-com-release']} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{{com}				CODE_SIGN_IDENTITY = "Apple Distribution";
				CODE_SIGN_STYLE = Manual;
				PROVISIONING_PROFILE_SPECIFIER = "{PERFIL_COMPARTIR}";
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{ids['lista-proy']} /* Build configuration list for PBXProject "PrivChat" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{ids['cfg-proy-debug']} /* Debug */,
				{ids['cfg-proy-release']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{ids['lista-obj']} /* Build configuration list for PBXNativeTarget "PrivChat" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{ids['cfg-obj-debug']} /* Debug */,
				{ids['cfg-obj-release']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{ids['lista-ext']} /* Build configuration list for PBXNativeTarget "PrivChatPantalla" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{ids['cfg-ext-debug']} /* Debug */,
				{ids['cfg-ext-release']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{ids['lista-com']} /* Build configuration list for PBXNativeTarget "PrivChatCompartir" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{ids['cfg-com-debug']} /* Debug */,
				{ids['cfg-com-release']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = {ids['proyecto']} /* Project object */;
}}
"""


def esquema() -> str:
    objetivo = ident("objetivo")
    ref = f'BlueprintIdentifier = "{objetivo}" BuildableName = "PrivChat.app" BlueprintName = "PrivChat" ReferencedContainer = "container:PrivChat.xcodeproj"'
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1500" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference BuildableIdentifier = "primary" {ref}/>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables/>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" {ref}/>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" {ref}/>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"/>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"/>
</Scheme>
"""


CONSTRUIR_DISPOSITIVO = """#!/bin/sh
# Archiva PrivChat para iPhone, exporta el .ipa firmado para la App Store y lo
# sube a App Store Connect (TestFlight), todo desde la linea de ordenes y con
# la clave de API (docs/diseno-apple.md, B3). Sin abrir Xcode.
#
#   sh construir-dispositivo.sh            # archivar + exportar + subir
#   sh construir-dispositivo.sh --solo-archivar
#
# La firma es automatica: con -allowProvisioningUpdates y la clave de API,
# xcodebuild crea (o reutiliza) el certificado Apple Distribution y el perfil
# en el portal. Hace falta que el identificador del paquete exista en el
# portal y que la app este creada en App Store Connect (eso lo hace el titular
# en la web; ver README.md).
set -e
cd "$(dirname "$0")"
export JAVA_HOME=$(ls -d ~/jdk/*/Contents/Home | head -1)
CLAVE_ID=${ASC_KEY_ID:?}
EMISOR=${ASC_ISSUER_ID:?}
CLAVE=${ASC_KEY:-$HOME/apple/AuthKey_$CLAVE_ID.p8}
# Firma manual (perfil de distribucion instalado por preparar-firma.sh); la clave de API es para la subida.
AUTH="-authenticationKeyPath $CLAVE -authenticationKeyID $CLAVE_ID -authenticationKeyIssuerID $EMISOR"
K=~/Library/Keychains/privchat-build.keychain-db
[ -f "$K" ] && security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$K" && security default-keychain -d user -s "$K"
[ -f "$CLAVE" ] || { echo "falta la clave de API en $CLAVE"; exit 1; }
if [ ! -f Assets.xcassets/AppIcon.appiconset/icono-1024.png ]; then
  # Quick Look rasteriza el SVG a 1024 (con alfa); aplanar-icono lo deja opaco, que es lo que exige el App Store.
  mkdir -p build && qlmanage -t -s 1024 -o build icono.svg >/dev/null 2>&1
  swiftc -O aplanar-icono.swift -o build/aplanar-icono && build/aplanar-icono build/icono.svg.png Assets.xcassets/AppIcon.appiconset/icono-1024.png
fi
rm -rf build/PrivChat.xcarchive build/export
xcodebuild -project PrivChat.xcodeproj -scheme PrivChat -configuration Release \\
  -destination 'generic/platform=iOS' -archivePath build/PrivChat.xcarchive archive $AUTH \\
  | grep -E "error|warning: .*(sign|provision)|\\*\\* ARCHIVE" || true
[ -d build/PrivChat.xcarchive ] || { echo "no hay archivo: fallo el archive"; exit 1; }
echo "archivo: $(du -sh build/PrivChat.xcarchive | cut -f1)"
[ "$1" = "--solo-archivar" ] && exit 0
xcodebuild -exportArchive -archivePath build/PrivChat.xcarchive -exportOptionsPlist ExportOptions.plist \\
  -exportPath build/export $AUTH | grep -E "error|\\*\\* EXPORT|Upload" || true
ls -la build/export 2>/dev/null || true
echo "subido a App Store Connect si arriba dice EXPORT SUCCEEDED (con destination=upload el .ipa no se queda en disco)"
"""


def main():
    escribir(AQUI / "PrivChat.xcodeproj" / "project.pbxproj", pbxproj())
    escribir(AQUI / "PrivChat.xcodeproj" / "xcshareddata" / "xcschemes" / "PrivChat.xcscheme", esquema())
    escribir(AQUI / "Info-xcode.plist", INFO_PLIST)
    escribir(AQUI / "PrivacyInfo.xcprivacy", PRIVACY)
    escribir(AQUI / "Assets.xcassets" / "Contents.json", ASSETS_CONTENTS)
    escribir(AQUI / "Assets.xcassets" / "AppIcon.appiconset" / "Contents.json", APPICON_CONTENTS)
    escribir(AQUI / "Assets.xcassets" / "Fondo.colorset" / "Contents.json", FONDO_CONTENTS)
    escribir(AQUI / "ExportOptions.plist", EXPORT_OPTIONS)
    escribir(AQUI / "construir-dispositivo.sh", CONSTRUIR_DISPOSITIVO)


if __name__ == "__main__":
    main()
