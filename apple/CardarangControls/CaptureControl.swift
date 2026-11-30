// The control for the lock screen and Control Center: a button that opens the capture sheet.

import AppIntents
import SwiftUI
import WidgetKit

@main
struct CardarangControls: WidgetBundle {
    var body: some Widget {
        CaptureControl()
    }
}

struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "my.w84.Cardarang.NewDraft") {
            ControlWidgetButton(action: NewDraftIntent()) {
                Label("New Draft", systemImage: "square.and.pencil")
            }
        }
        .displayName("New Draft")
        .description("Write the front of a new card.")
    }
}
