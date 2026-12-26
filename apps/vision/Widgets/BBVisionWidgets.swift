import SwiftUI
import WidgetKit

@main
struct BBVisionWidgets: WidgetBundle {
    var body: some Widget {
        OneCard()
        #if os(iOS)
            FlockActivity()
        #endif
    }
}
