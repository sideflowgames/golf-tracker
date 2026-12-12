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

    /// Raymond's bag (from 18 Birdies). Tracked shots replace these numbers after 3 shots per club.
    static let bag: [Club] = [
        Club(name: "Dr", manualYards: 260, brand: "Callaway"),
        Club(name: "3w", manualYards: 220, brand: "Alien Golf"),
        Club(name: "5hy", manualYards: 200, brand: "Cobra"),
        Club(name: "6i", manualYards: 135, brand: "Cobra"),
        Club(name: "7i", manualYards: 118, brand: "Cobra"),
        Club(name: "8i", manualYards: 100, brand: "Cobra"),
        Club(name: "9i", manualYards: 90, brand: "Cobra"),
        Club(name: "PW-46", manualYards: 85, brand: "Cobra"),
        Club(name: "SW-56", manualYards: 20, brand: "Cobra"),
        Club(name: "Putter", brand: "Cobra"),
    ]

    /// Names in the first version's default bag, used to swap it for the real bag once.
    static let oldDefaultNames: Set<String> = [
        "Driver", "3 Wood", "5 Wood", "4 Hybrid", "5 Iron", "6 Iron", "7 Iron", "8 Iron", "9 Iron",
        "Pitching Wedge", "Gap Wedge", "Sand Wedge", "Lob Wedge", "Putter",
    ]
}
