import SwiftUI
import WidgetKit

@main
struct MovieRouletteTuesdayWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WatchSpinOfTheDayComplication()
        WatchQuickSpinComplication()
    }
}
