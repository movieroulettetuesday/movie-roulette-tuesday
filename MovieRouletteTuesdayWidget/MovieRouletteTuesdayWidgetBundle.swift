import SwiftUI
import WidgetKit
import MRTCore

@main
struct MovieRouletteTuesdayWidgetBundle: WidgetBundle {
    var body: some Widget {
        SpinOfTheDayWidget()
        if #available(iOS 18.0, *) {
            SpinControl()
        }
    }
}
