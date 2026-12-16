// Deja un PNG sin canal alfa sobre el fondo del icono: el App Store rechaza
// iconos con transparencia. Quick Look (`qlmanage -t -s 1024`) rasteriza el
// SVG con alfa; esto lo aplana. Solo CoreGraphics e ImageIO, que funcionan
// en un proceso sin ventana (AppKit se cae ahi).
//   swiftc -O aplanar-icono.swift -o aplanar-icono && ./aplanar-icono entrada.png salida.png
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let argumentos = CommandLine.arguments
guard argumentos.count == 3,
      let fuente = CGImageSourceCreateWithURL(URL(fileURLWithPath: argumentos[1]) as CFURL, nil),
      let entrada = CGImageSourceCreateImageAtIndex(fuente, 0, nil) else {
    FileHandle.standardError.write("uso: aplanar-icono <entrada.png> <salida.png>\n".data(using: .utf8)!)
    exit(1)
}
let lado = 1024
let espacio = CGColorSpaceCreateDeviceRGB()
guard let contexto = CGContext(
    data: nil, width: lado, height: lado, bitsPerComponent: 8, bytesPerRow: 0, space: espacio,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
) else { exit(2) }
contexto.setFillColor(CGColor(red: 0x14 / 255.0, green: 0x18 / 255.0, blue: 0x1D / 255.0, alpha: 1))
contexto.fill(CGRect(x: 0, y: 0, width: lado, height: lado))
contexto.interpolationQuality = .high
contexto.draw(entrada, in: CGRect(x: 0, y: 0, width: lado, height: lado))
guard let salida = contexto.makeImage(),
      let destino = CGImageDestinationCreateWithURL(URL(fileURLWithPath: argumentos[2]) as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(3) }
CGImageDestinationAddImage(destino, salida, nil)
guard CGImageDestinationFinalize(destino) else { exit(4) }
print("icono: \(argumentos[2]) \(lado)x\(lado) sin alfa")
