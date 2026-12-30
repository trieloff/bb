import SwiftUI
import WidgetKit

@main
struct BBVisionWidgets: WidgetBundle {
    var body: some Widget {
        OneCard()
        Waterline()
        #if os(iOS)
            FlockActivity()
        #endif
    }
}
