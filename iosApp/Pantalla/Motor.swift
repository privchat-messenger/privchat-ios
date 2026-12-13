// Lo que hace la extensión de difusión de PrivChat (O333) sin ReplayKit delante, para poder probarlo en el simulador:
// las capturas llegan por `muestra`, se reducen y se enderezan, y cuando la app pide un fotograma (el cable está libre)
// se codifica con VideoToolbox y se le deja en el buzón del App Group. La app lo manda por `VIDEO_PANTALLA` como
// cualquier otro (cable y base, los de hoy).
//
// El buzón (`<App Group>/pantalla/`; los mismos nombres en `PantallaCompartida.ios.kt`):
//   latido       (extensión) CACurrentMediaTime cada medio segundo: está viva.
//   fin          (extensión) se acabó (la persona paró desde el sistema, o nos echaron).
//   fotograma    (extensión) «PCF1» | marcas(1: 1 clave, 2 negro) | ancho(2) | alto(2) | captura(8, CACurrentMediaTime) | Annex-B.
//   vista        (extensión) ancho(2) | alto(2) | RGBA: lo que ven los demás, en pequeño (solo para quien comparte).
//   latido-app   (app)       la app sigue en la llamada.
//   pide         (app)       el cable está libre: un fotograma más.
//   clave        (app)       el siguiente, clave.
//   delante      (app)       «desde hasta» (CACurrentMediaTime; hasta = 0 mientras sigue): PrivChat se ve en la
//                            pantalla. Lo que se captura entonces va en negro.
//   parar        (app)       se deja de compartir (lo pide la sala, o PrivChat se bloquea con el PIN).

import CoreMedia
import ImageIO
import Foundation
import QuartzCore

final class BuzonPantalla {
    static let grupo = "group.es.secureaudit.privchat"
    let dir: URL

    init?(dir: URL? = nil) {
        guard let d = dir ?? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: BuzonPantalla.grupo)?
            .appendingPathComponent("pantalla", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        self.dir = d
    }

    func ruta(_ n: String) -> URL { dir.appendingPathComponent(n) }
    func existe(_ n: String) -> Bool { FileManager.default.fileExists(atPath: ruta(n).path) }
    func borrar(_ n: String) { try? FileManager.default.removeItem(at: ruta(n)) }
    func leer(_ n: String) -> Data? { try? Data(contentsOf: ruta(n)) }

    /// Entero o nada y sin hueco: `.atomic` escribe al lado y renombra encima (rename(2) sustituye de una vez). Antes se
    /// borraba y luego se renombraba, y en ese instante no había `latido`: si la app leía justo entonces, daba la
    /// extensión por muerta y dejaba de compartir («No se ha podido compartir la pantalla»; visto en el simulador el 04-12).
    func escribir(_ n: String, _ d: Data) {
        try? d.write(to: ruta(n), options: .atomic)
    }

    func numeros(_ n: String) -> [Double] {
        guard let d = leer(n), let s = String(data: d, encoding: .utf8) else { return [] }
        return s.split(whereSeparator: { $0 == " " || $0 == "\n" }).compactMap { Double($0) }
    }
}

final class MotorPantalla {
    enum Razon {
        /// La app ha dicho «parar».
        case parada
        /// Nadie la ha pedido desde una sala (se empezó desde el Centro de control).
        case sinSala
        /// La app ya no está en la llamada.
        case sinApp
        /// El sistema no da codificador.
        case fallo
    }

    /// Lo que espera a la primera petición de la app antes de rendirse.
    static let esperaSalaS: Double = 20
    static let esperaAppS: Double = 10

    private let buzon: BuzonPantalla
    private let cola = DispatchQueue(label: "es.secureaudit.privchat.pantalla")
    private let escalador = Escalador()
    private let bucle: BuclePantallaIos
    private var temporizador: DispatchSourceTimer?
    private var alAcabar: ((Razon) -> Void)?
    private var acabado = false

    /// Las últimas capturas reducidas, con su hora: se codifica la más nueva que tenga ya [margen] s (si PrivChat se
    /// acaba de poner delante, la app aún no lo ha apuntado). Con cinco por segundo, cuatro bastan.
    private var anillo: [(img: ImagenNV12, t: Double)] = []
    static let margen: Double = 0.5
    private var capturada: Double = 0
    private var ultimaEscala: Double = 0
    private var ultimoMandado: Double = 0
    private var empezado: Double = 0
    private var pedidoAlguna = false
    private var delante: (Double, Double)? = nil
    private var trabajo: ImagenNV12?

    /// Cuánto se ha medido (para la prueba de memoria): fotogramas mandados y bytes.
    private(set) var mandados = 0
    private(set) var bytes = 0

    init(buzon: BuzonPantalla, codificador: CodificadorPantallaIos = CodificadorVT()) {
        self.buzon = buzon
        bucle = BuclePantallaIos(codificador: codificador)
    }

    static func ahora() -> Double { CACurrentMediaTime() }

    func empezar(alAcabar: @escaping (Razon) -> Void) {
        cola.sync {
            self.alAcabar = alAcabar
            for n in ["fin", "fotograma", "vista", "parar", "clave"] { buzon.borrar(n) }
            empezado = MotorPantalla.ahora()
            latir()
            let t = DispatchSource.makeTimerSource(queue: cola)
            t.schedule(deadline: .now() + 0.1, repeating: 0.1)
            t.setEventHandler { [weak self] in self?.tic() }
            t.resume()
            temporizador = t
        }
    }

    /// Una captura de ReplayKit (cualquier hilo). Se reduce como mucho cinco veces por segundo.
    func muestra(_ pb: CVPixelBuffer, orientacion: CGImagePropertyOrientation) {
        let t = MotorPantalla.ahora()
        cola.sync {
            if acabado || t - ultimaEscala < 0.2 { return }
            ultimaEscala = t
            let reusar = anillo.count >= 4 ? anillo.removeFirst().img : nil
            if let img = escalador.escalar(pb, cuartos: Escalador.cuartos(orientacion), en: reusar) {
                anillo.append((img, t))
            }
        }
    }

    /// Se acabó por el sistema (o la persona paró desde la barra roja).
    func acabar() {
        cola.sync {
            if acabado { return }
            acabado = true
            temporizador?.cancel()
            temporizador = nil
            bucle.cerrar()
            buzon.escribir("fin", Data("\(MotorPantalla.ahora())".utf8))
            buzon.borrar("latido")
        }
    }

    private var ultimoLatido: Double = 0

    private func latir() {
        let t = MotorPantalla.ahora()
        if t - ultimoLatido >= 0.5 {
            ultimoLatido = t
            buzon.escribir("latido", Data("\(t)".utf8))
        }
    }

    private func rendirse(_ r: Razon) {
        if acabado { return }
        let f = alAcabar
        acabado = true
        temporizador?.cancel()
        temporizador = nil
        bucle.cerrar()
        buzon.escribir("fin", Data("\(MotorPantalla.ahora())".utf8))
        buzon.borrar("latido")
        DispatchQueue.main.async { f?(r) }
    }

    /// Si lo capturado a [t] puede llevar PrivChat delante.
    private func tapada(_ t: Double) -> Bool {
        guard let d = delante else { return false }
        return t >= d.0 - MotorPantalla.margen && (d.1 == 0 || t <= d.1 + 1.0)
    }

    private func tic() {
        if acabado { return }
        let t = MotorPantalla.ahora()
        latir()
        if buzon.existe("parar") {
            buzon.borrar("parar")
            rendirse(.parada)
            return
        }
        let d = buzon.numeros("delante")
        delante = d.count >= 2 ? (d[0], d[1]) : nil
        let app = buzon.numeros("latido-app").first ?? 0
        if !pedidoAlguna {
            if buzon.existe("pide") { pedidoAlguna = true } else if t - empezado > MotorPantalla.esperaSalaS {
                rendirse(.sinSala)
                return
            }
        } else if t - app > MotorPantalla.esperaAppS {
            rendirse(.sinApp)
            return
        }
        if buzon.existe("clave") {
            buzon.borrar("clave")
            bucle.pedirClave()
        }
        guard buzon.existe("pide"), !buzon.existe("fotograma") else { return }
        if t - ultimoMandado < CuentasPantalla.intervaloMs / 1000 { return }
        // Lo recién capturado espera un poco: si PrivChat acaba de ponerse delante, la app aún no lo ha apuntado.
        guard let elegida = anillo.last(where: { t - $0.t >= MotorPantalla.margen }) else { return }
        let img = elegida.img
        capturada = elegida.t
        let negro = tapada(capturada)
        let a: ImagenNV12
        if negro {
            if trabajo?.ancho != img.ancho || trabajo?.alto != img.alto { trabajo = ImagenNV12(ancho: img.ancho, alto: img.alto) }
            trabajo!.negro()
            a = trabajo!
        } else {
            a = img
        }
        let salida: BuclePantallaIos.Salida
        do {
            salida = try bucle.paso(a, ahora: t * 1000)
        } catch {
            rendirse(.fallo)
            return
        }
        switch salida {
        case .nada:
            return
        case .noCabe:
            ultimoMandado = t
            return
        case let .fotograma(datos, clave):
            ultimoMandado = t
            var cab = Data("PCF1".utf8)
            cab.append(UInt8((clave ? 1 : 0) | (negro ? 2 : 0)))
            cab.append(contentsOf: MotorPantalla.u16(a.ancho) + MotorPantalla.u16(a.alto))
            var c = capturada
            cab.append(Data(bytes: &c, count: 8))
            buzon.borrar("pide")
            buzon.escribir("fotograma", cab + datos)
            buzon.escribir("vista", MotorPantalla.vista(a))
            mandados += 1
            bytes += datos.count
        }
    }

    static func u16(_ v: Int) -> [UInt8] { [UInt8(v & 0xff), UInt8((v >> 8) & 0xff)] }

    /// Lo que se manda, en pequeño (como mucho 360 de alto) y en RGBA, para quien comparte.
    static func vista(_ img: ImagenNV12) -> Data {
        let paso = max(1, (max(img.ancho, img.alto) + 359) / 360)
        let w = img.ancho / paso, h = img.alto / paso
        var out = Data(u16(w) + u16(h))
        out.reserveCapacity(4 + w * h * 4)
        var fila = [UInt8](repeating: 255, count: w * 4)
        for y in 0..<h {
            for x in 0..<w {
                let sx = x * paso, sy = y * paso
                let yy = Double(Int(img.y[sy * img.ancho + sx]) - 16) * 1.164
                let c = (sy / 2) * img.ancho + (sx / 2) * 2
                let u = Double(Int(img.uv[c]) - 128), v = Double(Int(img.uv[c + 1]) - 128)
                fila[x * 4] = UInt8(clamping: Int(yy + 1.596 * v))
                fila[x * 4 + 1] = UInt8(clamping: Int(yy - 0.392 * u - 0.813 * v))
                fila[x * 4 + 2] = UInt8(clamping: Int(yy + 2.017 * u))
            }
            out.append(contentsOf: fila)
        }
        return out
    }
}
