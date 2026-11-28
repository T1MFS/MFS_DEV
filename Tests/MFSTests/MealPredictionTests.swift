import XCTest
@testable import MFS

final class MealPredictionTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private var context: ForecastContext {
        ForecastContext(readings: [GlucoseReading(date: start, milligramsPerDeciliter: 120)])
    }

    private func food(carbs: Double = 40, protein: Double = 8) -> AcceptedFood {
        let product = OpenFoodFactsProduct(
            barcode: "", name: "Rice", brands: nil, servingSize: "whole meal", nutritionValues: [:],
            nutrientsPer100g: [.carbohydrates: carbs, .protein: protein], servingQuantity: 100, servingUnit: "g")
        return AcceptedFood(product: product, servings: 1)
    }

    func testSimpleFoodHandoffUsesAcceptedMealUntilTyped() {
        let profiles = InsulinProfileStore(defaults: UserDefaults(suiteName: "MealPredictionHandoff")!)
        let dosing = DosingStore(defaults: UserDefaults(suiteName: "MealPredictionHandoff")!)
        let inputs = DosingSummary.inputs(food: food(), profiles: profiles, dosing: dosing, glucose: nil)
        XCTAssertEqual(inputs.simpleCarbGrams, 40)
        XCTAssertEqual(inputs.simpleProteinGrams, 8)
        dosing.simpleCarbs = 50
        let typed = DosingSummary.inputs(food: food(), profiles: profiles, dosing: dosing, glucose: nil)
        XCTAssertEqual(typed.simpleCarbGrams, 50)
        XCTAssertEqual(typed.simpleProteinGrams, 10)
    }

    func testChosenDoseOverridesRecommendation() {
        let dosing = DosingStore(defaults: UserDefaults(suiteName: "MealPredictionChosen")!)
        var recommendation = DoseRecommendation(mode: .simple)
        recommendation.bolusUnits = 4
        XCTAssertEqual(dosing.chosenBolus(recommendation), 4)
        dosing.doseOverride = 3
        XCTAssertEqual(dosing.chosenBolus(recommendation), 3)
    }

    func testRampRisesAndInsulinFallsAfterTheLatestReading() {
        var forecaster = GlucoseForecaster()
        forecaster.foodInfluence = RiseInfluence.ramp(totalRise: 100, at: start)
        let rise = forecaster.points(context: context, horizon: 3 * 3600)
        XCTAssertEqual(rise.first?.milligramsPerDeciliter ?? 0, 120, accuracy: 1e-9)
        XCTAssertEqual(rise.last?.milligramsPerDeciliter ?? 0, 220, accuracy: 1e-6)

        forecaster = GlucoseForecaster()
        forecaster.doseInfluence = InsulinFallInfluence(doses: [DoseEvent(time: start, units: 2)], sensitivityMgdlPerUnit: 50)
        let fall = forecaster.points(context: context, horizon: 6 * 3600)
        XCTAssertLessThan(fall.last?.milligramsPerDeciliter ?? 999, 30)
        XCTAssertEqual(fall.last?.milligramsPerDeciliter ?? 0, 20, accuracy: 1)
    }

    func testPastEffectAlreadyInTheReadingIsNotCountedAgain() {
        // A meal that started an hour before the latest reading: only the rise after the reading is added.
        var forecaster = GlucoseForecaster()
        forecaster.foodInfluence = RiseInfluence.ramp(totalRise: 100, at: start.addingTimeInterval(-3600))
        let points = forecaster.points(context: context, horizon: 3 * 3600)
        XCTAssertEqual(points.first?.milligramsPerDeciliter ?? 0, 120, accuracy: 1e-9)
        XCTAssertLessThan(points.last?.milligramsPerDeciliter ?? 999, 220)
    }

    func testMealSpecificHasNoMealRiseButKeepsTheDose() {
        var recommendation = DoseRecommendation(mode: .mealSpecific)
        recommendation.bolusUnits = 2
        let forecaster = MealPrediction.forecaster(
            mode: .mealSpecific, food: food(), mealTime: start, formula: DoseFormula(), recommendation: recommendation,
            plannedUnits: 2, sensitivityMgdlPerUnit: 50, pastDoses: [])
        XCTAssertEqual(forecaster.foodInfluence.change(at: start.addingTimeInterval(3600), context: context), 0)
        XCTAssertLessThan(forecaster.doseInfluence.change(at: start.addingTimeInterval(3600), context: context), 0)
    }
}
