// La extensión de difusión de PrivChat (Broadcast Upload Extension, O333): compartir la pantalla del iPhone en una
// llamada de grupo. ReplayKit le da la pantalla entera; [MotorPantalla] hace el resto. Se empieza desde la sala con
// «Compartir pantalla» (RPSystemBroadcastPickerView) y se para desde la sala, desde la barra roja del sistema, o sola si
// PrivChat se bloquea con el PIN o deja la llamada.

import CoreMedia
import Foundation
import ReplayKit

@objc(PCPantallaHandler)
final class SampleHandler: RPBroadcastSampleHandler {
    private var motor: MotorPantalla?

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard let buzon = BuzonPantalla() else {
            finishBroadcastWithError(SampleHandler.error(.fallo))
            return
        }
        let m = MotorPantalla(buzon: buzon)
        motor = m
        m.empezar { [weak self] razon in self?.finishBroadcastWithError(SampleHandler.error(razon)) }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var o = CGImagePropertyOrientation.up
        if let n = CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber,
           let x = CGImagePropertyOrientation(rawValue: n.uint32Value) {
            o = x
        }
        motor?.muestra(pb, orientacion: o)
    }

    override func broadcastFinished() {
        motor?.acabar()
        motor = nil
    }

    /// Lo que el sistema le enseña a la persona al acabar (en su idioma, de los cuatro de PrivChat).
    static func error(_ r: MotorPantalla.Razon) -> NSError {
        let idioma = String((Locale.preferredLanguages.first ?? "en").prefix(2))
        let textos: [String: [String]] = [
            // parada, sinSala, sinApp, fallo
            "es": [
                "Has dejado de compartir la pantalla en PrivChat.",
                "Para compartir la pantalla, pulsa «Compartir pantalla» en una llamada de PrivChat.",
                "PrivChat ya no está en la llamada: se ha dejado de compartir la pantalla.",
                "No se ha podido compartir la pantalla.",
            ],
            "en": [
                "You stopped sharing your screen in PrivChat.",
                "To share your screen, tap “Share screen” in a PrivChat call.",
                "PrivChat is no longer in the call, so screen sharing stopped.",
                "Couldn’t share the screen.",
            ],
            "ru": [
                "Вы перестали показывать экран в PrivChat.",
                "Чтобы показать экран, нажмите «Показать экран» в звонке PrivChat.",
                "PrivChat больше не в звонке: показ экрана остановлен.",
                "Не удалось показать экран.",
            ],
            "zh": [
                "你已在 PrivChat 中停止共享屏幕。",
                "要共享屏幕，请在 PrivChat 通话中点按“共享屏幕”。",
                "PrivChat 已不在通话中，屏幕共享已停止。",
                "无法共享屏幕。",
            ],
        ]
        let t = textos[idioma] ?? textos["en"]!
        let i: Int
        switch r {
        case .parada: i = 0
        case .sinSala: i = 1
        case .sinApp: i = 2
        case .fallo: i = 3
        }
        return NSError(domain: "es.secureaudit.privchat.pantalla", code: i + 1, userInfo: [NSLocalizedDescriptionKey: t[i]])
    }
}
