import CarPlay

/// DoubbleVision on the car's own screen: what waits, and over it the talk, which
/// begins by itself.
final class CarScene: UIResponder, CPTemplateApplicationSceneDelegate {
    private var screen: CarScreen?

    func templateApplicationScene(
        _ scene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController
    ) {
        let screen = CarScreen(interfaceController, desk: CarDesk())
        self.screen = screen
        screen.open()
    }

    func templateApplicationScene(
        _ scene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        screen?.close()
        screen = nil
    }

    /// Whoever opens it, by hand or through Siri, wants to talk.
    func sceneWillEnterForeground(_ scene: UIScene) { screen?.talk() }

    func sceneDidBecomeActive(_ scene: UIScene) { screen?.isSeen = true }
    func sceneDidEnterBackground(_ scene: UIScene) { screen?.isSeen = false }
}
