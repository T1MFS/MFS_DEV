import Foundation

/// Glucose rise (mg/dl) that has built up `minutes` after a start time, from a per-minute cumulative table.
/// The forecast adds only what happens after the latest reading, since the reading already holds the past.
struct RiseInfluence: GlucoseInfluence {
    struct Event {
        var start: Date
        /// cumulative[m] is the total change m minutes after start.
        var cumulative: [Double]
    }

    var events: [Event]

    func change(at date: Date, context: ForecastContext) -> Double {
        guard let now = context.readings.max(by: { $0.date < $1.date })?.date else { return 0 }
        return events.reduce(0) { $0 + value(of: $1, at: date) - value(of: $1, at: now) }
    }

    private func value(of event: Event, at date: Date) -> Double {
        let minutes = date.timeIntervalSince(event.start) / 60
        guard minutes > 0, let last = event.cumulative.last else { return 0 }
        let lower = Int(minutes)
        guard lower + 1 < event.cumulative.count else { return last }
        let frac = minutes - Double(lower)
        return event.cumulative[lower] * (1 - frac) + event.cumulative[lower + 1] * frac
    }

    static func running(_ perMinute: [Double]) -> [Double] {
        var total = 0.0
        return perMinute.map { total += $0; return total }
    }

    /// Experimental model: the dose formula's own curve, read as mg/dl of rise per minute.
    static func formula(_ formula: DoseFormula, food: AcceptedFood, at start: Date) -> RiseInfluence {
        let perMinute = formula.curve(carbohydrate: food.totalCarbohydrates, fiber: food.totalFiber,
                                      protein: food.totalProtein, fat: food.totalFat).map { max($0 - formula.offset, 0) }
        return RiseInfluence(events: [Event(start: start, cumulative: running(perMinute))])
    }

    /// Simple model: the total rise arrives along a smooth ramp over `minutes`.
    static func ramp(totalRise: Double, over minutes: Int = 180, at start: Date) -> RiseInfluence {
        let table = (0...minutes).map { m -> Double in
            let x = Double(m) / Double(minutes)
            return totalRise * x * x * (3 - 2 * x)
        }
        return RiseInfluence(events: [Event(start: start, cumulative: table)])
    }
}

/// Insulin lowering glucose by units x sensitivity as the dose is used up, following the insulin action curve.
struct InsulinFallInfluence: GlucoseInfluence {
    var doses: [DoseEvent]
    var sensitivityMgdlPerUnit: Double
    var model = InsulinActionModel()

    func change(at date: Date, context: ForecastContext) -> Double {
        guard let now = context.readings.max(by: { $0.date < $1.date })?.date else { return 0 }
        return doses.reduce(0) { $0 + effect(of: $1, at: date) - effect(of: $1, at: now) }
    }

    private func effect(of dose: DoseEvent, at date: Date) -> Double {
        let elapsed = date.timeIntervalSince(dose.time)
        guard elapsed > 0 else { return 0 }
        return -dose.units * sensitivityMgdlPerUnit * (1 - model.percentRemaining(at: elapsed))
    }
}

enum MealPrediction {
    /// The forecaster for the selected dosing tab: that tab's meal rise, and the dose that will be given.
    /// `pastDoses` are boluses already delivered; `plannedUnits` is the dose chosen for this meal, if not yet taken.
    static func forecaster(mode: DosingMode, food: AcceptedFood?, mealTime: Date, formula: DoseFormula,
                           recommendation: DoseRecommendation, plannedUnits: Double?,
                           sensitivityMgdlPerUnit: Double?, pastDoses: [DoseEvent]) -> GlucoseForecaster {
        var forecaster = GlucoseForecaster()
        if food != nil {
            switch mode {
            case .experimental:
                if let food { forecaster.foodInfluence = RiseInfluence.formula(formula, food: food, at: mealTime) }
            case .simple:
                if let rise = recommendation.expectedRiseMgdl { forecaster.foodInfluence = RiseInfluence.ramp(totalRise: rise, at: mealTime) }
            case .mealSpecific:
                break
            }
        }
        guard let sensitivity = sensitivityMgdlPerUnit, sensitivity > 0 else { return forecaster }
        var doses = pastDoses
        if let units = plannedUnits, units > 0 { doses.append(DoseEvent(time: mealTime, units: units)) }
        if let rate = recommendation.enhancedBasalUnitsPerHour, let minutes = recommendation.enhancedBasalMinutes, minutes > 0 {
            // Spread the enhanced basal as a dose every 15 minutes.
            doses += stride(from: 0, to: minutes, by: 15).map {
                DoseEvent(time: mealTime.addingTimeInterval(Double($0) * 60), units: rate * 0.25)
            }
        }
        forecaster.doseInfluence = InsulinFallInfluence(doses: doses, sensitivityMgdlPerUnit: sensitivity)
        return forecaster
    }
}
