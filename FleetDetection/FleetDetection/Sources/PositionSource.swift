/// Contrat commun à toutes les sources de positions
/// (GPS réel, simulateur, plus tard serveur ou Firebase).
/// La détection ne connaît que ce contrat, pas la source réelle.
protocol PositionSource {
    /// Démarre la source. `onPosition` est appelée à chaque nouvelle position.
    func start(onPosition: @escaping (MobilePosition) -> Void)

    /// Arrête la source : plus aucune position n'est envoyée.
    func stop()
}
