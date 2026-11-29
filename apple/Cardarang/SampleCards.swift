// Cards in Swift until the Rust core is in the app; nothing here is stored.

import Foundation

struct SampleCard: Identifiable {
    let id = UUID()
    let front: String
    let back: String
}

/// The two grades: swipe right and swipe left. Rules: docs/adr/0004-binary-grading.md
enum Answer {
    case knew
    case forgot
}

enum SampleCards {
    static let all: [SampleCard] = [
        SampleCard(front: "die Ausrede", back: "the excuse"),
        SampleCard(front: "sich etwas einbilden", back: "to imagine something that isn't true"),
        SampleCard(front: "Feierabend", back: "the end of the working day"),
        SampleCard(front: "to bite the bullet", back: "to do something unpleasant that can't be avoided"),
        SampleCard(front: "Ohm's law", back: "U = R · I"),
        SampleCard(front: "What does a watchdog timer do?", back: "Resets the microcontroller unless the firmware restarts it in time."),
        SampleCard(front: "verschlimmbessern", back: "to make something worse by trying to improve it"),
        SampleCard(front: "the speed of light", back: "about 300 000 km/s"),
    ]
}
