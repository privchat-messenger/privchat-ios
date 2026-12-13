// VideoToolbox dentro de la extensión de difusión (O333): el H.264 de la pantalla compartida del iPhone.
//
// Los mismos ajustes que `h264_vt.rs` (Baseline, tiempo real, sin reordenar) más el QP de cada peldaño donde el sistema
// lo deja acotar (el máximo desde iOS 15, el mínimo desde iOS 16). Por qué aquí y no en la app: con la app al fondo,
// iOS no le deja el codificador por hardware (WebRTC lo anota en `RTCVideoEncoderH264`); la extensión sí lo tiene.

import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

final class CodificadorVT: CodificadorPantallaIos {
    private var sesion: VTCompressionSession?
    private var ancho = 0
    private var alto = 0
    private var n: Int64 = 0
    private var piscina: CVPixelBufferPool?

    func abrir(ancho: Int, alto: Int, peldano: CuentasPantalla.Peldano) -> Bool {
        cerrar()
        var s: VTCompressionSession?
        let r = VTCompressionSessionCreate(
            allocator: nil, width: Int32(ancho), height: Int32(alto), codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil, imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &s
        )
        guard r == noErr, let sesion = s else { return false }
        func poner(_ k: CFString, _ v: CFTypeRef) { VTSessionSetProperty(sesion, key: k, value: v) }
        poner(kVTCompressionPropertyKey_RealTime, kCFBooleanTrue)
        poner(kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_Baseline_AutoLevel)
        poner(kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse)
        poner(kVTCompressionPropertyKey_AverageBitRate, peldano.tasa as CFNumber)
        poner(kVTCompressionPropertyKey_MaxKeyFrameInterval, (CuentasPantalla.fpsDeclarados * 2) as CFNumber)
        poner(kVTCompressionPropertyKey_ExpectedFrameRate, CuentasPantalla.fpsDeclarados as CFNumber)
        if #available(iOS 15.0, *) { poner(kVTCompressionPropertyKey_MaxAllowedFrameQP, peldano.qpMax as CFNumber) }
        if #available(iOS 16.0, *) { poner(kVTCompressionPropertyKey_MinAllowedFrameQP, peldano.qpMin as CFNumber) }
        VTCompressionSessionPrepareToEncodeFrames(sesion)
        self.sesion = sesion
        self.ancho = ancho
        self.alto = alto
        piscina = VTCompressionSessionGetPixelBufferPool(sesion)
        return true
    }

    func codificar(_ imagen: ImagenNV12, clave: Bool) -> (Data, Bool)? {
        guard let sesion = sesion, imagen.ancho == ancho, imagen.alto == alto else { return nil }
        guard let pb = buferDe(imagen) else { return nil }
        n += 1
        let pts = CMTime(value: n, timescale: Int32(CuentasPantalla.fpsDeclarados))
        let props: CFDictionary? = clave ? [kVTEncodeFrameOptionKey_ForceKeyFrame: kCFBooleanTrue] as CFDictionary : nil
        var salida: (Data, Bool)?
        let r = VTCompressionSessionEncodeFrame(sesion, imageBuffer: pb, presentationTimeStamp: pts, duration: .invalid,
                                                frameProperties: props, infoFlagsOut: nil) { estado, _, muestra in
            guard estado == noErr, let m = muestra else { return }
            salida = CodificadorVT.annexB(m)
        }
        guard r == noErr else { return nil }
        VTCompressionSessionCompleteFrames(sesion, untilPresentationTimeStamp: pts)
        return salida
    }

    func cerrar() {
        if let s = sesion {
            VTCompressionSessionCompleteFrames(s, untilPresentationTimeStamp: .invalid)
            VTCompressionSessionInvalidate(s)
        }
        sesion = nil
        piscina = nil
    }

    private func buferDe(_ img: ImagenNV12) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        if let p = piscina {
            CVPixelBufferPoolCreatePixelBuffer(nil, p, &pb)
        }
        if pb == nil {
            let attrs = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
            CVPixelBufferCreate(nil, img.ancho, img.alto, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attrs, &pb)
        }
        guard let b = pb else { return nil }
        CVPixelBufferLockBaseAddress(b, [])
        defer { CVPixelBufferUnlockBaseAddress(b, []) }
        copiarPlano(img.y, ancho: img.ancho, alto: img.alto, a: b, plano: 0)
        copiarPlano(img.uv, ancho: img.ancho, alto: img.alto / 2, a: b, plano: 1)
        return b
    }

    private func copiarPlano(_ datos: [UInt8], ancho: Int, alto: Int, a b: CVPixelBuffer, plano: Int) {
        guard let base = CVPixelBufferGetBaseAddressOfPlane(b, plano) else { return }
        let fila = CVPixelBufferGetBytesPerRowOfPlane(b, plano)
        datos.withUnsafeBufferPointer { src in
            for y in 0..<alto {
                memcpy(base + y * fila, src.baseAddress! + y * ancho, ancho)
            }
        }
    }

    /// AVCC de VideoToolbox → Annex-B, con el SPS/PPS (el SPS con su VUI) delante del clave.
    static func annexB(_ muestra: CMSampleBuffer) -> (Data, Bool)? {
        var clave = true
        if let adj = CMSampleBufferGetSampleAttachmentsArray(muestra, createIfNecessary: false) as? [[CFString: Any]],
           let d = adj.first, let noSync = d[kCMSampleAttachmentKey_NotSync] as? Bool {
            clave = !noSync
        }
        guard let bloque = CMSampleBufferGetDataBuffer(muestra) else { return nil }
        let largo = CMBlockBufferGetDataLength(bloque)
        var avcc = [UInt8](repeating: 0, count: largo)
        guard CMBlockBufferCopyDataBytes(bloque, atOffset: 0, dataLength: largo, destination: &avcc) == noErr else { return nil }
        var parametros = [[UInt8]]()
        if clave, let f = CMSampleBufferGetFormatDescription(muestra) {
            var cuantos = 0
            if CMVideoFormatDescriptionGetH264ParameterSetAtIndex(f, parameterSetIndex: 0, parameterSetPointerOut: nil,
                                                                  parameterSetSizeOut: nil, parameterSetCountOut: &cuantos,
                                                                  nalUnitHeaderLengthOut: nil) == noErr {
                for i in 0..<cuantos {
                    var p: UnsafePointer<UInt8>?
                    var l = 0
                    if CMVideoFormatDescriptionGetH264ParameterSetAtIndex(f, parameterSetIndex: i, parameterSetPointerOut: &p,
                                                                          parameterSetSizeOut: &l, parameterSetCountOut: nil,
                                                                          nalUnitHeaderLengthOut: nil) == noErr, let p = p {
                        parametros.append(Array(UnsafeBufferPointer(start: p, count: l)))
                    }
                }
            }
        }
        return (Data(SpsIos.annexB(avcc: avcc, parametros: parametros)), clave)
    }
}
