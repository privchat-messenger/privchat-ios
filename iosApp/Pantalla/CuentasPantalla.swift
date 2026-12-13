// Las cuentas de la pantalla compartida del iPhone (O333, docs/diseno-compartir-pantalla.md §8): lo que hace
// `BuclePantalla` + `CuentasPantallaComun` (nucleo, commonMain), aquí en Swift porque la extensión de difusión no puede
// cargar el framework de Kotlin (con Compose, Tor y la base pasa de lejos los ~50 MB que le deja iOS).
//
// ES UNA COPIA: si cambia `CuentasPantallaComun` o `BuclePantalla.paso`, cambia esto igual. Lo comprueba
// `iosApp/Pantalla/prueba/` en el simulador con los mismos casos que `BuclePantallaJvmTest`.
//
// Y la VUI de «no reordeno» del SPS de VideoToolbox, copia de `sps_sin_reordenar` (camara-jni/src/h264_vt.rs): sin
// ella un decodificador prudente retiene fotogramas (Windows ~470 ms; a dos fotogramas por segundo, segundos).

import Foundation

enum CuentasPantalla {
    static let anchoMax = 1280
    static let altoMax = 720
    /// `EncuadreVideo.MAX_FOTOGRAMA`.
    static let maxFotograma = 120_000
    static let limiteFotograma = 118_000
    static let esperaQuietaMaxMs: Double = 3_000
    static let volverASubirMs: Double = 15_000
    static let cambioPorMil = 100
    static let cambioMovimientoPorMil = 20
    /// Como mucho dos por segundo (`FPS_MAX`).
    static let intervaloMs: Double = 500
    static let fpsDeclarados = 15

    struct Peldano: Equatable {
        let tasa: Int
        let qpMin: Int
        let qpMax: Int
    }

    static let peldanos: [Peldano] = [
        Peldano(tasa: 1_100_000, qpMin: 32, qpMax: 38), Peldano(tasa: 1_100_000, qpMin: 34, qpMax: 40),
        Peldano(tasa: 1_100_000, qpMin: 36, qpMax: 42), Peldano(tasa: 1_100_000, qpMin: 38, qpMax: 44),
        Peldano(tasa: 450_000, qpMin: 40, qpMax: 48), Peldano(tasa: 280_000, qpMin: 42, qpMax: 51),
        Peldano(tasa: 140_000, qpMin: 44, qpMax: 51),
    ]

    /// `CuentasPantallaComun.tamano`: dentro de 1280×720 (de pie, 720×1280), sin agrandar y en pares.
    static func tamano(_ w: Int, _ h: Int, vertical: Bool) -> (Int, Int) {
        if w <= 0 || h <= 0 { return (2, 2) }
        let anchoMax = (vertical && h > w) ? altoMax : self.anchoMax
        let altoMax2 = (vertical && h > w) ? self.anchoMax : altoMax
        let f = min(1.0, Double(anchoMax) / Double(w), Double(altoMax2) / Double(h))
        let tw = max(2, Int((Double(w) * f).rounded(.down)) & ~1)
        let th = max(2, Int((Double(h) * f).rounded(.down)) & ~1)
        return (tw, th)
    }

    /// `CuentasPantallaComun.muestra`: la luminancia de un punto de cada 4×4.
    static func muestra(_ y: UnsafePointer<UInt8>, fila: Int, _ w: Int, _ h: Int) -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(((w + 3) / 4) * ((h + 3) / 4))
        var yy = 0
        while yy < h {
            var x = 0
            while x < w {
                out.append(y[yy * fila + x])
                x += 4
            }
            yy += 4
        }
        return out
    }

    /// `CuentasPantallaComun.cambioPorMil`.
    static func cambioPorMil(_ antes: [UInt8]?, _ ahora: [UInt8]) -> Int {
        guard let antes = antes, antes.count == ahora.count, !ahora.isEmpty else { return 1000 }
        var distintos = 0
        for i in 0..<ahora.count where abs(Int(antes[i]) - Int(ahora[i])) > 24 { distintos += 1 }
        return distintos * 1000 / ahora.count
    }
}

/// El codificador de una plataforma, como `CodificadorPantalla` (nucleo).
protocol CodificadorPantallaIos: AnyObject {
    func abrir(ancho: Int, alto: Int, peldano: CuentasPantalla.Peldano) -> Bool
    /// El fotograma en Annex-B (un clave lleva delante su SPS/PPS) y si es clave; nil si no salió nada.
    func codificar(_ imagen: ImagenNV12, clave: Bool) -> (Data, Bool)?
    func cerrar()
}

/// Un NV12 de [ancho]×[alto] con sus dos planos (sin relleno al final de cada fila).
final class ImagenNV12 {
    let ancho: Int
    let alto: Int
    var y: [UInt8]
    var uv: [UInt8]

    init(ancho: Int, alto: Int) {
        self.ancho = ancho
        self.alto = alto
        y = [UInt8](repeating: 16, count: ancho * alto)
        uv = [UInt8](repeating: 128, count: ancho * alto / 2)
    }

    /// Negro (lo que se manda mientras PrivChat está delante).
    func negro() {
        for i in 0..<y.count { y[i] = 16 }
        for i in 0..<uv.count { uv[i] = 128 }
    }
}

/// `BuclePantalla.paso`, la misma lógica: reducir ya viene hecho (lo hace el sistema), esperar a que se quede quieta,
/// claves y la escalera. No es seguro entre hilos: todo desde la misma cola.
final class BuclePantallaIos {
    enum Salida: Equatable {
        case nada
        case fotograma(Data, clave: Bool)
        case noCabe(Int)
    }

    private let codificador: CodificadorPantallaIos
    private(set) var escalon = 0
    private var abierto = false
    private var ancho = 0
    private var alto = 0
    private var forzarClave = true
    private var anterior: [UInt8]?
    private var cambiandoDesde: Double = 0
    private var clavePendiente = false
    private var ultimoExceso: Double = 0

    init(codificador: CodificadorPantallaIos) {
        self.codificador = codificador
    }

    func pedirClave() { forzarClave = true }

    private func abrir() throws {
        guard codificador.abrir(ancho: ancho, alto: alto, peldano: CuentasPantalla.peldanos[escalon]) else {
            throw NSError(domain: "PrivChatPantalla", code: 1, userInfo: [NSLocalizedDescriptionKey: "sin codificador a \(ancho)x\(alto)"])
        }
        abierto = true
    }

    /// Una captura ya reducida a su tamaño ([img]) a [ahora] ms. Lanza si el sistema no da codificador.
    func paso(_ img: ImagenNV12, ahora: Double) throws -> Salida {
        var nuevo = false
        if !abierto || img.ancho != ancho || img.alto != alto {
            if abierto { codificador.cerrar() }
            ancho = img.ancho
            alto = img.alto
            try abrir()
            forzarClave = true
            nuevo = true
        }
        let m = img.y.withUnsafeBufferPointer { CuentasPantalla.muestra($0.baseAddress!, fila: ancho, ancho, alto) }
        let cambio = CuentasPantalla.cambioPorMil(anterior, m)
        anterior = m
        let moviendose = !nuevo && cambio >= CuentasPantalla.cambioMovimientoPorMil
        if moviendose {
            if cambiandoDesde == 0 { cambiandoDesde = ahora }
            clavePendiente = true
            if ahora - cambiandoDesde < CuentasPantalla.esperaQuietaMaxMs { return .nada }
        }
        cambiandoDesde = moviendose ? ahora : 0
        let clave = forzarClave || clavePendiente || cambio > CuentasPantalla.cambioPorMil
        forzarClave = false
        clavePendiente = false
        if clave && !nuevo && escalon > 0 && ahora - ultimoExceso > CuentasPantalla.volverASubirMs {
            escalon -= 1
            codificador.cerrar()
            try abrir()
            nuevo = true
        }
        // El primer fotograma de un codificador nuevo sin QP acotado no aplica la tasa (escritorio, 30-11): se tira uno.
        if nuevo { _ = codificador.codificar(img, clave: true) }
        var r = codificador.codificar(img, clave: clave)
        while let x = r, x.0.count > CuentasPantalla.limiteFotograma, escalon < CuentasPantalla.peldanos.count - 1 {
            escalon += 1
            ultimoExceso = ahora
            codificador.cerrar()
            try abrir()
            _ = codificador.codificar(img, clave: true)
            r = codificador.codificar(img, clave: true)
        }
        guard let s = r, !s.0.isEmpty else { return .nada }
        if s.0.count > CuentasPantalla.maxFotograma {
            forzarClave = true
            return .noCabe(s.0.count)
        }
        return .fotograma(s.0, clave: s.1)
    }

    func cerrar() {
        if abierto { codificador.cerrar() }
        abierto = false
    }
}

// MARK: - El SPS (copia de camara-jni/src/h264_vt.rs)

private struct LectorBits {
    let b: [UInt8]
    var p = 0

    mutating func bit() -> UInt32? {
        guard p >> 3 < b.count else { return nil }
        let v = (b[p >> 3] >> (7 - UInt8(p & 7))) & 1
        p += 1
        return UInt32(v)
    }

    mutating func bits(_ n: Int) -> UInt32? {
        var v: UInt32 = 0
        for _ in 0..<n {
            guard let x = bit() else { return nil }
            v = (v << 1) | x
        }
        return v
    }

    mutating func ue() -> UInt32? {
        var ceros = 0
        while true {
            guard let x = bit() else { return nil }
            if x != 0 { break }
            ceros += 1
            if ceros > 31 { return nil }
        }
        guard let resto = bits(ceros) else { return nil }
        return (UInt32(1) << UInt32(ceros)) - 1 + resto
    }
}

private struct EscritorBits {
    var b = [UInt8]()
    var n = 0

    mutating func bit(_ v: UInt32) {
        if n % 8 == 0 { b.append(0) }
        if v & 1 == 1 { b[b.count - 1] |= UInt8(1 << (7 - (n % 8))) }
        n += 1
    }

    mutating func bits(_ v: UInt32, _ cuantos: Int) {
        var i = cuantos - 1
        while i >= 0 {
            bit((v >> UInt32(i)) & 1)
            i -= 1
        }
    }

    mutating func ue(_ v: UInt32) {
        let x = v + 1
        let largo = 32 - x.leadingZeroBitCount
        bits(0, largo - 1)
        bits(x, largo)
    }
}

enum SpsIos {
    static func sinPrevencion(_ b: ArraySlice<UInt8>) -> [UInt8] {
        var o = [UInt8]()
        o.reserveCapacity(b.count)
        var ceros = 0
        for x in b {
            if ceros >= 2 && x == 3 {
                ceros = 0
                continue
            }
            o.append(x)
            ceros = x == 0 ? ceros + 1 : 0
        }
        return o
    }

    static func conPrevencion(_ b: [UInt8]) -> [UInt8] {
        var o = [UInt8]()
        o.reserveCapacity(b.count + 4)
        var ceros = 0
        for x in b {
            if ceros >= 2 && x <= 3 {
                o.append(3)
                ceros = 0
            }
            o.append(x)
            ceros = x == 0 ? ceros + 1 : 0
        }
        return o
    }

    /// El SPS (con su byte de cabecera) con la VUI de «no reordeno» añadida; o nil si no es un Baseline/Main sin VUI.
    static func sinReordenar(_ sps: [UInt8]) -> [UInt8]? {
        guard sps.count >= 4, sps[0] & 0x1f == 7 else { return nil }
        var r = LectorBits(b: sinPrevencion(sps[1...]))
        var w = EscritorBits()
        guard let perfil = r.bits(8), [66, 77, 88].contains(perfil) else { return nil }
        w.bits(perfil, 8)
        guard let restr = r.bits(8), let nivel = r.bits(8) else { return nil }
        w.bits(restr, 8)
        w.bits(nivel, 8)
        guard let id = r.ue(), let log2 = r.ue(), let poc = r.ue() else { return nil }
        w.ue(id)
        w.ue(log2)
        w.ue(poc)
        if poc == 0 {
            guard let x = r.ue() else { return nil }
            w.ue(x)
        } else if poc == 1 {
            return nil
        }
        guard let refs = r.ue(), let huecos = r.bit(), let anchoMb = r.ue(), let altoMb = r.ue(), let soloCuadros = r.bit() else { return nil }
        w.ue(refs)
        w.bit(huecos)
        w.ue(anchoMb)
        w.ue(altoMb)
        w.bit(soloCuadros)
        if soloCuadros == 0 {
            guard let x = r.bit() else { return nil }
            w.bit(x)
        }
        guard let directo = r.bit(), let recorte = r.bit() else { return nil }
        w.bit(directo)
        w.bit(recorte)
        if recorte == 1 {
            for _ in 0..<4 {
                guard let x = r.ue() else { return nil }
                w.ue(x)
            }
        }
        guard let vui = r.bit() else { return nil }
        w.bit(1)
        if vui == 0 {
            for _ in 0..<4 { w.bit(0) } // aspect_ratio, overscan, video_signal_type, chroma_loc
            w.bit(0); w.bit(0); w.bit(0); w.bit(0) // timing, nal_hrd, vcl_hrd, pic_struct
        } else {
            // Ya trae VUI (el VideoToolbox del simulador la pone, con el rango de color) pero sin decir que no reordena:
            // se copia tal cual hasta pic_struct_present_flag y se le añade la restricción. Esto el de Rust no lo hace.
            guard copiarVuiHastaRestriccion(&r, &w) else { return nil }
        }
        w.bit(1) // bitstream_restriction_flag
        w.bit(1) // motion_vectors_over_pic_boundaries_flag
        w.ue(2)
        w.ue(1)
        w.ue(16)
        w.ue(16)
        w.ue(0) // max_num_reorder_frames
        w.ue(max(refs, 1)) // max_dec_frame_buffering
        w.bit(1) // rbsp_stop_one_bit
        while w.n % 8 != 0 { w.bit(0) }
        return [sps[0]] + conPrevencion(w.b)
    }

    /// Copia de [r] a [w] la VUI desde aspect_ratio_info_present_flag hasta pic_struct_present_flag. False si ya trae
    /// bitstream_restriction (entonces se deja el SPS como está) o si no se entiende.
    private static func copiarVuiHastaRestriccion(_ r: inout LectorBits, _ w: inout EscritorBits) -> Bool {
        func bit() -> UInt32? {
            guard let x = r.bit() else { return nil }
            w.bit(x)
            return x
        }
        func bits(_ n: Int) -> UInt32? {
            guard let x = r.bits(n) else { return nil }
            w.bits(x, n)
            return x
        }
        func ue() -> UInt32? {
            guard let x = r.ue() else { return nil }
            w.ue(x)
            return x
        }
        func hrd() -> Bool {
            guard let cpb = ue(), bits(4) != nil, bits(4) != nil, cpb < 32 else { return false }
            for _ in 0...Int(cpb) { guard ue() != nil, ue() != nil, bit() != nil else { return false } }
            return bits(20) != nil // los cuatro largos de 5 bits
        }
        guard let aspecto = bit() else { return false }
        if aspecto == 1 {
            guard let idc = bits(8) else { return false }
            if idc == 255 { guard bits(32) != nil else { return false } }
        }
        guard let overscan = bit() else { return false }
        if overscan == 1 { guard bit() != nil else { return false } }
        guard let senal = bit() else { return false }
        if senal == 1 {
            guard bits(4) != nil, let color = bit() else { return false }
            if color == 1 { guard bits(24) != nil else { return false } }
        }
        guard let croma = bit() else { return false }
        if croma == 1 { guard ue() != nil, ue() != nil else { return false } }
        guard let tiempo = bit() else { return false }
        if tiempo == 1 { guard bits(32) != nil, bits(32) != nil, bit() != nil else { return false } }
        guard let nal = bit() else { return false }
        if nal == 1 { guard hrd() else { return false } }
        guard let vcl = bit() else { return false }
        if vcl == 1 { guard hrd() else { return false } }
        if nal == 1 || vcl == 1 { guard bit() != nil else { return false } } // low_delay_hrd_flag
        guard bit() != nil else { return false } // pic_struct_present_flag
        guard let restriccion = r.bit(), restriccion == 0 else { return false }
        return true
    }

    /// AVCC (cada NAL con su longitud de 4 bytes delante) → Annex-B, sin delimitadores ni SEI; con [parametros] (SPS y
    /// PPS) delante si es clave.
    static func annexB(avcc: [UInt8], parametros: [[UInt8]]) -> [UInt8] {
        var salida = [UInt8]()
        salida.reserveCapacity(avcc.count + 64)
        for ps in parametros {
            salida += [0, 0, 0, 1]
            salida += sinReordenar(ps) ?? ps
        }
        var i = 0
        while i + 4 <= avcc.count {
            let n = Int(avcc[i]) << 24 | Int(avcc[i + 1]) << 16 | Int(avcc[i + 2]) << 8 | Int(avcc[i + 3])
            i += 4
            if n == 0 || i + n > avcc.count { break }
            let tipo = avcc[i] & 0x1f
            if tipo != 6 && tipo != 9 {
                salida += [0, 0, 0, 1]
                salida += avcc[i..<(i + n)]
            }
            i += n
        }
        return salida
    }
}
