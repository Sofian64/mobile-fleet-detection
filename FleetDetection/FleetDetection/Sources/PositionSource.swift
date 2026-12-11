/// Common contract for all position sources
/// (real GPS, simulator, later a server or Firebase).
/// The detection only knows this contract, not the actual source.
protocol PositionSource {
    /// Starts the source. `onPosition` is called for each new position.
    func start(onPosition: @escaping (MobilePosition) -> Void)

    /// Stops the source: no more positions are sent.
    func stop()
}
