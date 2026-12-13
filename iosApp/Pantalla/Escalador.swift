// De lo que da ReplayKit (la pantalla entera, de pie tal como está el panel, con su orientación aparte) a lo que se
// codifica: derecho, reducido a `CuentasPantalla.tamano(…, vertical: true)` y en NV12 de rango de vídeo (como la cámara:
// el SPS no lleva VUI de color y los decodificadores suponen rango de vídeo).
//
// Con Accelerate (vImage) y no con VTPixelTransferSession, que es de iOS 16: PrivChat va desde iOS 15.

import Accelerate
import CoreVideo
import Foundation
import ImageIO

final class Escalador {
    /// Cuartos de vuelta en el sentido del reloj para enderezar lo que da ReplayKit (`RPVideoSampleOrientationKey`).
    static func cuartos(_ orientacion: CGImagePropertyOrientation) -> Int {
        switch orientacion {
        case .right, .rightMirrored: return 1
        case .down, .downMirrored: return 2
        case .left, .leftMirrored: return 3
        default: return 0
        }
    }

    private var y = vImage_Buffer()
    private var uv = vImage_Buffer()
    private var tmp = [UInt8]()
    private var tamY = (0, 0)
    // Rango completo (0-255) → de vídeo (16-235 y 16-240).
    private static let lutY: [UInt8] = (0..<256).map { UInt8(16 + ($0 * 219 + 127) / 255) }
    private static let lutC: [UInt8] = (0..<256).map { UInt8(clamping: 128 + (($0 - 128) * 224 + (($0 >= 128) ? 127 : -127)) / 255) }

    deinit {
        free(y.data)
        free(uv.data)
    }

    /// [pb] derecho y reducido en [destino] (que se rehace si cambia el tamaño). Nil si el formato no se entiende.
    func escalar(_ pb: CVPixelBuffer, cuartos: Int, en destino: ImagenNV12?) -> ImagenNV12? {
        let formato = CVPixelBufferGetPixelFormatType(pb)
        let w = CVPixelBufferGetWidth(pb)
        let h = CVPixelBufferGetHeight(pb)
        let derechoW = cuartos % 2 == 1 ? h : w
        let derechoH = cuartos % 2 == 1 ? w : h
        let (tw, th) = CuentasPantalla.tamano(derechoW, derechoH, vertical: true)
        // Antes de girar.
        let sw = cuartos % 2 == 1 ? th : tw
        let sh = cuartos % 2 == 1 ? tw : th
        let img = (destino?.ancho == tw && destino?.alto == th) ? destino! : ImagenNV12(ancho: tw, alto: th)
        reservar(sw, sh)
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let completo: Bool
        switch formato {
        case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange:
            completo = formato == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            guard var srcY = plano(pb, 0, w, h), var srcUV = plano(pb, 1, w / 2, h / 2) else { return nil }
            guard vImageScale_Planar8(&srcY, &y, nil, vImage_Flags(kvImageHighQualityResampling)) == kvImageNoError,
                  vImageScale_CbCr8(&srcUV, &uv, nil, vImage_Flags(kvImageHighQualityResampling)) == kvImageNoError else { return nil }
        case kCVPixelFormatType_32BGRA:
            completo = true
            guard escalarBGRA(pb, w, h, sw, sh) else { return nil }
        default:
            return nil
        }
        girar(cuartos: cuartos, sw: sw, sh: sh, completo: completo, en: img)
        return img
    }

    private func plano(_ pb: CVPixelBuffer, _ i: Int, _ w: Int, _ h: Int) -> vImage_Buffer? {
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pb, i) else { return nil }
        return vImage_Buffer(data: base, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: CVPixelBufferGetBytesPerRowOfPlane(pb, i))
    }

    private func reservar(_ sw: Int, _ sh: Int) {
        if tamY == (sw, sh) { return }
        free(y.data)
        free(uv.data)
        y = vImage_Buffer(data: malloc(sw * sh), height: vImagePixelCount(sh), width: vImagePixelCount(sw), rowBytes: sw)
        uv = vImage_Buffer(data: malloc(sw * sh / 2), height: vImagePixelCount(sh / 2), width: vImagePixelCount(sw / 2), rowBytes: sw)
        tamY = (sw, sh)
    }

    /// BGRA (por si ReplayKit lo diera así): reducido con vImage y pasado a NV12 de rango completo con Rec. 601.
    private func escalarBGRA(_ pb: CVPixelBuffer, _ w: Int, _ h: Int, _ sw: Int, _ sh: Int) -> Bool {
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return false }
        var src = vImage_Buffer(data: base, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: CVPixelBufferGetBytesPerRow(pb))
        if tmp.count != sw * sh * 4 { tmp = [UInt8](repeating: 0, count: sw * sh * 4) }
        let ok = tmp.withUnsafeMutableBytes { t -> Bool in
            var dst = vImage_Buffer(data: t.baseAddress, height: vImagePixelCount(sh), width: vImagePixelCount(sw), rowBytes: sw * 4)
            return vImageScale_ARGB8888(&src, &dst, nil, vImage_Flags(kvImageHighQualityResampling)) == kvImageNoError
        }
        guard ok else { return false }
        let py = y.data.assumingMemoryBound(to: UInt8.self)
        let puv = uv.data.assumingMemoryBound(to: UInt8.self)
        for yy in 0..<sh {
            for x in 0..<sw {
                let o = (yy * sw + x) * 4
                let b = Int(tmp[o]), g = Int(tmp[o + 1]), r = Int(tmp[o + 2])
                py[yy * sw + x] = UInt8(clamping: (77 * r + 150 * g + 29 * b + 128) >> 8)
                if yy % 2 == 0 && x % 2 == 0 {
                    let c = (yy / 2) * sw + x
                    puv[c] = UInt8(clamping: ((-43 * r - 85 * g + 128 * b + 128) >> 8) + 128)
                    puv[c + 1] = UInt8(clamping: ((128 * r - 107 * g - 21 * b + 128) >> 8) + 128)
                }
            }
        }
        return true
    }

    /// De `y`/`uv` (sw×sh, sin girar) a [img] girada [cuartos] cuartos de vuelta en el sentido del reloj, en rango de vídeo.
    private func girar(cuartos: Int, sw: Int, sh: Int, completo: Bool, en img: ImagenNV12) {
        let py = y.data.assumingMemoryBound(to: UInt8.self)
        let puv = uv.data.assumingMemoryBound(to: UInt8.self)
        let tw = img.ancho, th = img.alto
        let ly = Escalador.lutY, lc = Escalador.lutC
        img.y.withUnsafeMutableBufferPointer { dy in
            for oy in 0..<th {
                for ox in 0..<tw {
                    let (sx, sy) = Escalador.origen(ox, oy, cuartos, sw, sh)
                    let v = py[sy * sw + sx]
                    dy[oy * tw + ox] = completo ? ly[Int(v)] : v
                }
            }
        }
        let cw = tw / 2, ch = th / 2, scw = sw / 2, sch = sh / 2
        img.uv.withUnsafeMutableBufferPointer { duv in
            for oy in 0..<ch {
                for ox in 0..<cw {
                    let (sx, sy) = Escalador.origen(ox, oy, cuartos, scw, sch)
                    let s = sy * sw + sx * 2
                    let d = oy * tw + ox * 2
                    duv[d] = completo ? lc[Int(puv[s])] : puv[s]
                    duv[d + 1] = completo ? lc[Int(puv[s + 1])] : puv[s + 1]
                }
            }
        }
    }

    /// El punto de origen (en la imagen sin girar, [sw]×[sh]) del punto ([ox], [oy]) de la girada.
    static func origen(_ ox: Int, _ oy: Int, _ cuartos: Int, _ sw: Int, _ sh: Int) -> (Int, Int) {
        switch cuartos {
        case 1: return (oy, sh - 1 - ox) // en el sentido del reloj
        case 2: return (sw - 1 - ox, sh - 1 - oy)
        case 3: return (sw - 1 - oy, ox) // en contra
        default: return (ox, oy)
        }
    }
}
