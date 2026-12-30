// The cabin check needs the same gear ratios and engine load without loading the street.
extension SoundScene {
    /// engine speed for every metre a second, gear by gear
    static let ratio: [[Float]] = [
        [520, 305, 208, 152, 116], [480, 285, 196, 142, 108], [510, 335, 240, 180, 140, 112], [500, 295, 198, 140, 105],
        [480, 285, 190, 138, 104], [520, 310, 215, 158, 120], [300, 190, 130, 95, 75], [0]
    ]
    static let idle: [Float] = [820, 780, 900, 780, 760, 800, 600, 1800],
        low: [Float] = [2500, 2300, 3200, 1900, 2000, 2700, 1450, 0], high: [Float] = [5200, 5000, 7200, 3300, 3700, 5900, 2150, 0],
        down: [Float] = [1250, 1200, 1700, 1050, 1100, 1400, 850, 0]
    /// the work an engine does just to keep the speed
    static func roll(_ s: Float) -> Float { smooth(0.8, 3, s) * (0.16 + 0.011 * s) }
    /// turns and load of a car that has kept its speed for a while, for tests
    static func steady(_ k: Int, _ s: Float) -> (Float, Float) {
        let l = roll(s), r = ratio[k], up = mix(low[k], high[k], l * l), g = r.firstIndex { s * $0 <= up } ?? r.count - 1
        return (max(idle[k], s * r[g], idle[k] + (k == 6 ? 500 : 1100) * l * smooth(7, 1, s)), l)
    }
}
