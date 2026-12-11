import Foundation

enum Presets {
    /// Silver Springs Shores scorecard from public listings (men's ratings). Check against the
    /// card at the course and fix anything in Courses. Stroke index is left for you to fill in.
    static let silverSpringsShores: Course = {
        let pars = [4, 4, 4, 5, 3, 4, 5, 3, 4, 4, 5, 4, 3, 4, 4, 3, 4, 5]
        return Course(
            name: "Silver Springs Shores",
            holes: pars.enumerated().map { HoleInfo(number: $0.offset + 1, par: $0.element) },
            tees: [
                TeeSet(name: "Gold", rating: 74.3, slope: 136,
                       yards: [399, 365, 385, 495, 201, 368, 505, 170, 400, 460, 507, 449, 217, 380, 430, 205, 414, 585]),
                TeeSet(name: "Blue", rating: 72.3, slope: 132,
                       yards: [382, 353, 373, 475, 187, 348, 479, 157, 369, 414, 493, 420, 183, 345, 400, 190, 399, 572]),
                TeeSet(name: "White", rating: 70.3, slope: 130,
                       yards: [361, 342, 356, 451, 174, 327, 445, 144, 347, 378, 477, 393, 158, 328, 378, 175, 362, 555]),
                TeeSet(name: "Green", rating: 67.6, slope: 126),
                TeeSet(name: "Silver", rating: 65.8, slope: 122,
                       yards: [334, 295, 295, 401, 134, 292, 403, 97, 315, 282, 422, 293, 113, 283, 312, 143, 338, 432]),
            ]
        )
    }()

    static let courses: [Course] = [silverSpringsShores]

    /// Starting distances until your own shots are tracked. Edit them in the Bag tab.
    private static let startingDistances: [(String, Int)] = [
        ("Driver", 230), ("3 Wood", 210), ("5 Wood", 195), ("4 Hybrid", 185),
        ("5 Iron", 170), ("6 Iron", 160), ("7 Iron", 150), ("8 Iron", 140), ("9 Iron", 130),
        ("Pitching Wedge", 120), ("Gap Wedge", 105), ("Sand Wedge", 90), ("Lob Wedge", 70),
    ]

    static let bag: [Club] = startingDistances.map { Club(name: $0.0, manualYards: $0.1) } + [Club(name: "Putter")]
}
