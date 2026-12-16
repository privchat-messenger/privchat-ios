// Pruebas de la extensión de difusión (O333) en el simulador, sin ReplayKit: se corren con `simctl spawn` sobre un
// aparato de pruebas (nunca los de la persona). Ver `iosApp/Pantalla/prueba/correr.sh`.
//
//   Prueba casos                 los casos de BuclePantallaJvmTest, el SPS y el giro
//   Prueba motor <dir> <seg> <A|B> [salida.h264]
//        el motor entero contra un buzón de [dir], con capturas sintéticas de 1179×2556 (las de un iPhone 15/16 Pro)
//        a 30 por segundo, haciendo de app (pide, recoge, «delante» un rato) y midiendo la memoria.
//        A = codifica con VideoToolbox aquí; B = solo reduce y deja el NV12 (lo que haría si codificara la app).

import CoreMedia
import CoreVideo
import Darwin
import Foundation
import ImageIO
import QuartzCore

var fallos = 0
func comprobar(_ c: Bool, _ que: String, linea: Int = #line) {
    if !c {
        fallos += 1
        print("FALLO (l. \(linea)): \(que)")
    }
}

final class Falso: CodificadorPantallaIos {
    var claveEn: (Int) -> Int
    let darCodificador: Bool
    var abiertos = [(Int, Int, Int)]()
    var codificados = 0
    var cerrados = 0
    private var escalon = 0
    init(claveEn: @escaping (Int) -> Int = { _ in 60_000 }, darCodificador: Bool = true) {
        self.claveEn = claveEn
        self.darCodificador = darCodificador
    }
    func abrir(ancho: Int, alto: Int, peldano: CuentasPantalla.Peldano) -> Bool {
        escalon = CuentasPantalla.peldanos.firstIndex(of: peldano)!
        abiertos.append((ancho, alto, escalon))
        return darCodificador
    }
    func codificar(_ imagen: ImagenNV12, clave: Bool) -> (Data, Bool)? {
        codificados += 1
        return (Data(count: clave ? claveEn(escalon) : 2_000), clave)
    }
    func cerrar() { cerrados += 1 }
}

/// «Opción B»: no codifica; deja el NV12 tal cual (lo que se le pasaría a la app).
final class SinCodificar: CodificadorPantallaIos {
    let buzon: BuzonPantalla
    init(buzon: BuzonPantalla) { self.buzon = buzon }
    func abrir(ancho: Int, alto: Int, peldano: CuentasPantalla.Peldano) -> Bool { true }
    /// El NV12 entero al buzón (lo que leería la app) y unos bytes de mentira al bucle, para que no salte la escalera.
    func codificar(_ imagen: ImagenNV12, clave: Bool) -> (Data, Bool)? {
        buzon.escribir("nv12", Data(imagen.y) + Data(imagen.uv))
        return (Data(count: 1_000), clave)
    }
    func cerrar() {}
}

func lisa(_ w: Int, _ h: Int, _ luz: UInt8) -> ImagenNV12 {
    let i = ImagenNV12(ancho: w, alto: h)
    for k in 0..<i.y.count { i.y[k] = luz }
    return i
}

/// Blanca con las [filas] de arriba (de 16) en negro.
func conFilas(_ w: Int, _ h: Int, _ filas: Int) -> ImagenNV12 {
    let i = ImagenNV12(ancho: w, alto: h)
    for y in 0..<h { for x in 0..<w { i.y[y * w + x] = y < h * filas / 16 ? 16 : 235 } }
    return i
}

func esFotograma(_ s: BuclePantallaIos.Salida) -> (Data, Bool)? {
    if case let .fotograma(d, c) = s { return (d, c) }
    return nil
}

func casos() throws {
    // Tamaños (CuentasPantallaComun.tamano).
    comprobar(CuentasPantalla.tamano(1920, 1080, vertical: false) == (1280, 720), "1920×1080")
    comprobar(CuentasPantalla.tamano(1080, 2400, vertical: true) == (576, 1280), "de pie a 576×1280")
    comprobar(CuentasPantalla.tamano(2400, 1080, vertical: true) == (1280, 576), "tumbado a 1280×576")
    comprobar(CuentasPantalla.tamano(1179, 2556, vertical: true) == (590, 1280), "iPhone 15 Pro de pie")

    // elPrimeroEsClaveYLoQuietoVaComoP (ya reducida: 1280×720).
    do {
        let f = Falso()
        let b = BuclePantallaIos(codificador: f)
        let p = esFotograma(try b.paso(lisa(1280, 720, 235), ahora: 0))
        comprobar(p?.1 == true, "el primero, clave")
        comprobar(f.abiertos.count == 1 && f.abiertos[0] == (1280, 720, 0), "un codificador en el primer peldaño")
        comprobar(f.codificados == 2, "el primero de un codificador nuevo se tira")
        comprobar(esFotograma(try b.paso(lisa(1280, 720, 235), ahora: 500))?.1 == false, "quieto, P")
        b.pedirClave()
        comprobar(esFotograma(try b.paso(lisa(1280, 720, 235), ahora: 1000))?.1 == true, "pedido, clave")
    }
    // Girar: otro tamaño, codificador nuevo y clave.
    do {
        let b = BuclePantallaIos(codificador: Falso())
        _ = try b.paso(lisa(576, 1280, 16), ahora: 0)
        comprobar(esFotograma(try b.paso(lisa(1280, 576, 16), ahora: 500))?.1 == true, "girado, clave")
    }
    // unCambioGrandeEsperaAQueSeQuedeQuietaYMandaClave.
    do {
        let b = BuclePantallaIos(codificador: Falso())
        _ = try b.paso(conFilas(1280, 720, 0), ahora: 0)
        comprobar(try b.paso(conFilas(1280, 720, 1), ahora: 500) == .nada, "se mueve: nada")
        comprobar(try b.paso(conFilas(1280, 720, 2), ahora: 1000) == .nada, "sigue: nada")
        comprobar(esFotograma(try b.paso(conFilas(1280, 720, 2), ahora: 1500))?.1 == true, "quieta: clave")
        var t: Double = 2000, filas = 3, mandados = 0
        while t <= 6000 {
            if esFotograma(try b.paso(conFilas(1280, 720, filas % 16), ahora: t)) != nil { mandados += 1 }
            filas += 1
            t += 500
        }
        comprobar(mandados >= 1, "lo que no para manda cada tanto")
        let b2 = BuclePantallaIos(codificador: Falso())
        _ = try b2.paso(lisa(640, 480, 235), ahora: 0)
        _ = try b2.paso(lisa(640, 480, 16), ahora: 500)
        comprobar(esFotograma(try b2.paso(lisa(640, 480, 16), ahora: 1000))?.1 == true, "cambio de golpe: clave")
    }
    // laEscaleraBajaSiNoCabeYSubeA15Segundos.
    do {
        let f = Falso(claveEn: { $0 < 2 ? 130_000 : 90_000 })
        let b = BuclePantallaIos(codificador: f)
        let r = esFotograma(try b.paso(lisa(1280, 720, 16), ahora: 0))
        comprobar(r?.0.count == 90_000 && b.escalon == 2, "baja dos peldaños")
        comprobar(f.abiertos.map { $0.2 } == [0, 1, 2], "abiertos 0,1,2")
        f.claveEn = { _ in 60_000 }
        b.pedirClave()
        _ = try b.paso(lisa(1280, 720, 16), ahora: 10_000)
        comprobar(b.escalon == 2, "a los 10 s, todavía no")
        b.pedirClave()
        _ = try b.paso(lisa(1280, 720, 16), ahora: 16_000)
        comprobar(b.escalon == 1, "a los 16 s, sube")
    }
    // loQueNoCabeNiAbajoNoSeMandaYElSiguienteEsClave.
    do {
        let f = Falso(claveEn: { _ in 125_000 })
        let b = BuclePantallaIos(codificador: f)
        comprobar(try b.paso(lisa(1280, 720, 16), ahora: 0) == .noCabe(125_000), "no cabe")
        comprobar(b.escalon == CuentasPantalla.peldanos.count - 1, "en el último peldaño")
        f.claveEn = { _ in 50_000 }
        comprobar(esFotograma(try b.paso(lisa(1280, 720, 16), ahora: 500))?.1 == true, "el siguiente, clave")
    }
    // Sin codificador, lanza; cerrar cierra.
    do {
        var lanzo = false
        do { _ = try BuclePantallaIos(codificador: Falso(darCodificador: false)).paso(lisa(64, 64, 16), ahora: 0) } catch { lanzo = true }
        comprobar(lanzo, "sin codificador lanza")
        let f = Falso()
        let b = BuclePantallaIos(codificador: f)
        _ = try b.paso(lisa(64, 64, 16), ahora: 0)
        b.cerrar()
        comprobar(f.cerrados == 1, "cerrar")
    }
    // El SPS de VideoToolbox del 08-11 (el de h264_vt.rs) gana la VUI, y solo una vez.
    do {
        let sps: [UInt8] = [0x27, 0x42, 0x00, 0x0c, 0xab, 0x40, 0xa0, 0xfc, 0x80, 0x00]
        let nuevo = SpsIos.sinReordenar(sps)
        comprobar(nuevo != nil && Array(nuevo![0..<4]) == Array(sps[0..<4]) && nuevo!.count > sps.count, "SPS con VUI")
        comprobar(nuevo.flatMap { SpsIos.sinReordenar($0) } == nil, "la VUI no se pone dos veces")
        // El del simulador de iOS 26.3 (04-12): ya trae VUI (rango de vídeo) sin la restricción; se le añade.
        if let conVui = ProcessInfo.processInfo.environment["PRIVCHAT_SPS_VUI"].map({ h in stride(from: 0, to: h.count, by: 2).map { UInt8(h[h.index(h.startIndex, offsetBy: $0)..<h.index(h.startIndex, offsetBy: $0 + 2)], radix: 16)! } }) {
            let n2 = SpsIos.sinReordenar(conVui)
            comprobar(n2 != nil && n2!.count > conVui.count, "SPS con VUI previa: se le añade la restricción")
            comprobar(n2.flatMap { SpsIos.sinReordenar($0) } == nil, "y solo una vez")
            print("SPS con VUI ahora: \(n2.map { $0.map { String(format: "%02x", $0) }.joined() } ?? "nil")")
        }
        print("SPS antes: \(sps.map { String(format: "%02x", $0) }.joined())")
        print("SPS ahora: \(nuevo!.map { String(format: "%02x", $0) }.joined())")
    }
    // El giro: una marca arriba a la izquierda de lo que da ReplayKit (de pie) acaba donde debe.
    do {
        for (cuartos, esperado) in [(0, "arriba-izq"), (1, "arriba-der"), (2, "abajo-der"), (3, "abajo-izq")] {
            let pb = sintetica(1179, 2556, marca: true, n: 0)
            let img = Escalador().escalar(pb, cuartos: cuartos, en: nil)!
            let w = img.ancho, h = img.alto
            func luz(_ x: Int, _ y: Int) -> Int { Int(img.y[y * w + x]) }
            let esquinas = ["arriba-izq": luz(4, 4), "arriba-der": luz(w - 5, 4), "abajo-der": luz(w - 5, h - 5), "abajo-izq": luz(4, h - 5)]
            let donde = esquinas.max { $0.value < $1.value }!.key
            comprobar(donde == esperado, "giro \(cuartos): la marca está \(donde), no \(esperado) (\(w)×\(h))")
            comprobar(cuartos % 2 == 0 ? (w, h) == (590, 1280) : (w, h) == (1280, 590), "tamaño girado \(cuartos): \(w)×\(h)")
            comprobar(img.y.allSatisfy { $0 >= 16 && $0 <= 235 }, "rango de vídeo")
        }
    }
}

/// Una captura de [w]×[h] en NV12 de rango completo (lo que da ReplayKit), con IOSurface: filas de «texto» que cambian
/// con [n] y, si [marca], un cuadro blanco arriba a la izquierda sobre fondo oscuro.
func sintetica(_ w: Int, _ h: Int, marca: Bool, n: Int) -> CVPixelBuffer {
    var pb: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
    CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, attrs, &pb)
    let b = pb!
    CVPixelBufferLockBaseAddress(b, [])
    let y = CVPixelBufferGetBaseAddressOfPlane(b, 0)!.assumingMemoryBound(to: UInt8.self)
    let fy = CVPixelBufferGetBytesPerRowOfPlane(b, 0)
    let uv = CVPixelBufferGetBaseAddressOfPlane(b, 1)!.assumingMemoryBound(to: UInt8.self)
    let fuv = CVPixelBufferGetBytesPerRowOfPlane(b, 1)
    for yy in 0..<h {
        for x in 0..<w {
            var v: UInt8
            if marca {
                v = (yy < 300 && x < 300) ? 255 : 0
            } else {
                // Renglones de «letras»: bloques de 6×10 que dependen de la línea, el renglón y [n] (desplazamiento).
                let renglon = (yy + n * 7) / 24
                let enLetra = (yy + n * 7) % 24 < 14 && (x / 8) % 9 != 8
                v = enLetra && ((x / 8 &* 31 &+ renglon &* 17) % 5 != 0) ? 30 : 245
            }
            y[yy * fy + x] = v
        }
    }
    for yy in 0..<(h / 2) { for x in 0..<w { uv[yy * fuv + x] = 128 } }
    CVPixelBufferUnlockBaseAddress(b, [])
    return b
}

func huella() -> (Double, Double) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return (Double(info.phys_footprint) / 1_048_576, Double(info.ledger_phys_footprint_peak) / 1_048_576)
}

/// Solo la extensión, contra el buzón de verdad de la app (`<App Group>/pantalla` del simulador): ReplayKit no corre en
/// el simulador (no hay `replayd`), así que esto hace de él con capturas sintéticas y deja que la app real pida, recoja
/// y mande por Tor. No borra el buzón: es el de la app.
func soloExtension(dir: String, segundos: Double) {
    let buzon = BuzonPantalla(dir: URL(fileURLWithPath: dir))!
    let m = MotorPantalla(buzon: buzon, codificador: CodificadorVT())
    var razon: MotorPantalla.Razon?
    m.empezar { razon = $0 }
    let ini = CACurrentMediaTime()
    var n = 0
    while CACurrentMediaTime() - ini < segundos && razon == nil {
        let t = CACurrentMediaTime() - ini
        m.muestra(sintetica(1179, 2556, marca: false, n: Int(t / 1.5)), orientacion: .up)
        n += 1
        Thread.sleep(forTimeInterval: 1.0 / 30)
    }
    if razon == nil { m.acabar() }
    print("extensión: \(n) capturas, fin: \(razon.map { "\($0)" } ?? "plazo"), buzón: \(buzon.existe("fin") ? "fin escrito" : "sin fin")")
}

func motor(dir: String, segundos: Double, opcion: String, salida: String?) {
    let d = URL(fileURLWithPath: dir)
    try? FileManager.default.removeItem(at: d)
    let buzon = BuzonPantalla(dir: d)!
    let (base, _) = huella()
    print(String(format: "memoria al empezar: %.1f MB", base))
    let m = MotorPantalla(buzon: buzon, codificador: opcion == "B" ? SinCodificar(buzon: buzon) : CodificadorVT())
    var razon: MotorPantalla.Razon?
    m.empezar { razon = $0 }
    // Una cola de capturas como la de ReplayKit: 30 por segundo; cada 1,5 s la pantalla «se desplaza».
    let capturas = DispatchQueue(label: "capturas")
    var n = 0
    let ini = CACurrentMediaTime()
    final class Vivo: @unchecked Sendable { var si = true }
    let vivo = Vivo()
    capturas.async {
        while vivo.si {
            let t = CACurrentMediaTime() - ini
            let pb = sintetica(1179, 2556, marca: false, n: Int(t / 1.5))
            // A mitad, el teléfono se tumba diez segundos.
            let o: CGImagePropertyOrientation = (t > segundos / 2 && t < segundos / 2 + 10) ? .right : .up
            m.muestra(pb, orientacion: o)
            n += 1
            Thread.sleep(forTimeInterval: 1.0 / 30)
        }
    }
    // La app: pide cuando el cable está libre (aquí, siempre), recoge y, de 8 a 12 s, PrivChat está delante.
    var recibidos = 0, claves = 0, negros = 0, bytes = 0, pico = 0.0
    var flujo = Data()
    var tamanos = Set<String>()
    while CACurrentMediaTime() - ini < segundos {
        let t = CACurrentMediaTime()
        buzon.escribir("latido-app", Data("\(t)".utf8))
        let r = t - ini
        if r > 8 && r < 12 { if !buzon.existe("delante") { buzon.escribir("delante", Data("\(t) 0".utf8)) } }
        if r >= 12, let v = buzon.numeros("delante").first, buzon.numeros("delante").last == 0 {
            buzon.escribir("delante", Data("\(v) \(t)".utf8))
        }
        if let f = buzon.leer("fotograma") {
            buzon.borrar("fotograma")
            recibidos += 1
            if f[4] == 1 { claves += 1 }
            let w = Int(f[5]) | Int(f[6]) << 8, h = Int(f[7]) | Int(f[8]) << 8
            tamanos.insert("\(w)x\(h)")
            let datos = f.subdata(in: 17..<f.count)
            bytes += datos.count
            if opcion == "A" { flujo.append(datos) }
            if let v = buzon.leer("vista"), v.count > 8 {
                // Negro: la vista entera oscura.
                let px = v.subdata(in: 4..<v.count)
                var suma = 0
                var i = 0
                while i < px.count { suma += Int(px[i]); i += 4 * 97 }
                if suma / max(1, px.count / (4 * 97)) < 20 { negros += 1 }
            }
        }
        if !buzon.existe("pide") && !buzon.existe("fotograma") { buzon.escribir("pide", Data()) }
        pico = max(pico, huella().0)
        Thread.sleep(forTimeInterval: 0.05)
    }
    vivo.si = false
    buzon.escribir("parar", Data())
    Thread.sleep(forTimeInterval: 0.5)
    let (ahora, picoLedger) = huella()
    print(String(format: "opción %@: %d capturas, %d fotogramas (%d claves, %d negros), %d bytes, tamaños %@",
                 opcion, n, recibidos, claves, negros, bytes, tamanos.sorted().joined(separator: ",")))
    print(String(format: "memoria: al empezar %.1f MB, pico visto %.1f MB, pico del sistema %.1f MB, al acabar %.1f MB",
                 base, pico, picoLedger, ahora))
    print("fin: \(razon.map { "\($0)" } ?? "sin razón"), buzón: \(buzon.existe("fin") ? "fin escrito" : "sin fin")")
    if let s = salida, opcion == "A" {
        try? flujo.write(to: URL(fileURLWithPath: s))
        print("flujo H.264 en \(s)")
    }
}

@main
struct Prueba {
    static func main() throws {
        let a = CommandLine.arguments
        if a.count > 1 && a[1] == "extension" {
            soloExtension(dir: a[2], segundos: Double(a[3]) ?? 60)
            return
        }
        if a.count > 1 && a[1] == "motor" {
            motor(dir: a[2], segundos: Double(a[3]) ?? 30, opcion: a[4], salida: a.count > 5 ? a[5] : nil)
            exit(0)
        }
        try casos()
        print(fallos == 0 ? "CASOS: todos bien" : "CASOS: \(fallos) fallos")
        exit(fallos == 0 ? 0 : 1)
    }
}
