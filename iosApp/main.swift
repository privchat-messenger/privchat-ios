import UIKit
import PrivChatApp

class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let ventana = UIWindow(frame: UIScreen.main.bounds)
        ventana.rootViewController = Principal_iosKt.MainViewController()
        ventana.makeKeyAndVisible()
        window = ventana
        return true
    }

    // El enlace de invitación (docs/diseno-enlace-invitacion.md §3.4): un
    // Universal Link a https://privchat.wiki/i#… llega como actividad de
    // navegación; se le pasa a Kotlin, que lo atiende cuando la pantalla
    // principal está (con el PIN ya puesto). Nada se abre ni se pide por red.
    func application(_ application: UIApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void) -> Bool {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb, let url = userActivity.webpageURL else { return false }
        EnlaceEntranteKt.recibirEnlace(url: url.absoluteString)
        return true
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))
