// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import GRDB
import SQLiteData
import Foundation
import BakingRecipeStrings

@Table("Recipe")
public struct Recipe: BakingRecipeRecord {
    //MARK: Properties
    
    /// unique id of the recipe
    /// optional so that you can instantiate a record before it gets inserted and gains an id (by `didInsert(with:for:)`)
    public var id: Int64?
    
    ///name of the recipe
    /// - Note: Should only be used to set not to get. Use formatted name instead
    public var name: String
    
    /// small text containing some Info about the recipe
    public var info: String
    
    /// wether the recipe is a favorite
    public var isFavorite: Bool = false
    
    ///how difficult the recipe is
    public var difficulty: Difficulty = .easy
    
    ///wether the "date" property is the end date or the start date
    public var inverted: Bool = false
    
    ///for how many items eg breads, rolls, etc the the ingredients are set
    @Column(as: Decimal.DoubleRepresentation?.self)
    public var times: Decimal? = Decimal(integerLiteral: 1)
    
    ///date thats either the start or the end point of the recipe
    public var date: Date = Date()
    
    ///data of the image for the recipe
    public var imageData: Data?
    
    /// number used for sorting
    public var number: Int
    
    public init(name: String = "", number: Int) {
        self.id = nil
        self.name = name
        self.info = ""
        self.isFavorite = false
        self.difficulty = .easy
        self.inverted = false
        self.times = Decimal(integerLiteral: 1)
        self.date = Date()
        self.imageData = nil
        self.number = number
    }
    
    /// formatted text for times
    public var timesText: String{
        get{
            if self.times != nil, let text = piecesText(for: times! as NSNumber) {
                return text
            }
            return piecesText(for: 1)!
        }
        set{
            if let int = Int(newValue){
                self.times = Decimal(integerLiteral: int)
            } else{
                self.times = nil
            }
        }
    }
    
    /// the number of pieces to divide by when calculating amounts:
    /// times is nil or 0 in old data and in imported files without a quantity, that counts as one piece
    public var timesForScaling: Decimal {
        guard let times, times > 0 else { return 1 }
        return times
    }

    /// timesText + indivialMass given a total Mass, e. g. 12 pieces, 11 g each
    public func timesTextWithIndivialMass(with totalMass: Double) -> String {
        let pieces = NSDecimalNumber(decimal: self.timesForScaling).doubleValue
        return Strings.piecesWithMass(self.timesText, mass: (totalMass/pieces).formattedMass)
    }

    /// the number of pieces with the plural form of the displayed (rounded) number, e. g. "12 pieces"
    private func piecesText(for times: NSNumber) -> String? {
        guard let timesString = numberFormatter.string(from: times) else { return nil }
        let shownValue = numberFormatter.number(from: timesString)?.doubleValue ?? times.doubleValue
        return Strings.piecesCount(shownValue, formatted: timesString)
    }

    private var numberFormatter: NumberFormatter {
        let formatter = NumberFormatter()
        formatter.maximumFractionDigits = 1
        formatter.numberStyle = .decimal
        return formatter
    }
    
    /// scale the times text with a factor
    private func timesTextScaled(with factor: Double) -> String {
        if self.times != nil, let text = piecesText(for: self.times! * Decimal(factor) as NSNumber) {
            return text
        }
        return piecesText(for: 1)!

    }
}

func is24Hour() -> Bool {
    let dateFormat = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: Locale.current)!

    return dateFormat.firstIndex(of: "a") == nil
}


///date formatter with custom dateFormat
public var dateFormatter: DateFormatter{
    let formatter = DateFormatter()
    if is24Hour() {
        formatter.dateFormat = "dd.MM.yy',' HH:mm"
    } else {
        formatter.dateFormat = "dd.MM.yy',' hh:mm a"
    }
    return formatter
}

public typealias RecipeTransferType = (recipe: Recipe, stepIngredients: [(step: Step, ingredients: [Ingredient])])

//MARK: - Formatted Properties
public extension Recipe {
    ///formatted Name with a standart value
    ///should be used when displaying the name
    var formattedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Strings.unnamedRecipe : name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    static var example: RecipeTransferType {
        let vollkornMehl = Ingredient(stepId: 1, name: "Vollkornmehl", amount: 50, type: .flour, number: 0)
        let anstellgut = Ingredient(stepId: 1, name: "Anstellgut TA 200", amount: 120, type: .ta200, number: 1)
        let olivenöl = Ingredient(stepId: 1, name: "Olivenöl", amount: 40, type: .bulkLiquid, number: 2)
        let saaten = Ingredient(stepId: 1, name: "Saaten", amount: 30, type: .other, number: 3)
        let salz = Ingredient(stepId: 1, name: "Salz", amount: 5, type: .other, number: 4)
        
        let schritt1 = Step(name: "Mischen", duration: 2*60, temperature: 20, recipeId: 1, number: 0)
        
        let backen = Step(name: "Backen", duration: 18*60, notes: "170˚ C", recipeId: 1, number: 1)
        
        return (Recipe(name: "Sauerteigcracker", number: 0), [(schritt1, [vollkornMehl, anstellgut, olivenöl, saaten, salz]), (backen, [])])
    }
    
    static func complexExample(number: Int) -> RecipeTransferType {
        let recipe = Recipe(name: "Komplexes Rezept", number: number)
        var sub = Step(name: "Sauerteig", temperature: 30, recipeId: Int64(number), number: 1)
        sub.superStepId = 1
        let mehl = Ingredient(stepId: 1, name: "Mehl", amount: 200, type: .flour, number: 0)
        let wasser = Ingredient(stepId: 1, name: "Wasser", amount: 100, type: .bulkLiquid, number: 1)
        let step = Step(name: "Hauptteig", duration: 1800, temperature: 26, recipeId: Int64(number), number: 0)
        let mehl2 = Ingredient(stepId: 0, name: "Mehl", amount: 200, type: .flour, number: 0)
        let wasser2 = Ingredient(stepId: 0, name: "Wasser", amount: 100, type: .bulkLiquid, number: 1)
        
        return (recipe, [(step, [mehl2, wasser2]), (sub, [mehl, wasser])])
    }

    static func multilayerSubstepExample(number: Int) -> RecipeTransferType {
        let recipe = Recipe(name: "multilayer", number: number)
        let schritt1 = Step(name: "Schritt", duration: 60, recipeId: Int64(number), number: 1)

        var s1sub1 = Step(name: "s1sub1", duration: 900, recipeId: Int64(number), number: 2)
        s1sub1.superStepId = 1

        var s1sub1sub = Step(name: "s1sub1sub", duration: 1200, recipeId: Int64(number), number: 3)
        s1sub1sub.superStepId = 2

        var s1sub2 = Step(name: "s1sub2", duration: 600, recipeId: Int64(number), number: 4)
        s1sub2.superStepId = 1

        var s1sub2sub = Step(name: "s1sub2sub", duration: 1800, recipeId: Int64(number), number: 5)
        s1sub2sub.superStepId = 4

        var s1sub2subsub = Step(name: "s1sub2subsub", duration: 400, recipeId: Int64(number), number: 6)
        s1sub2subsub.superStepId = 5

        let schritt2 = Step(name: "s2", duration: 390, recipeId: Int64(number), number: 7)
        return (recipe, [(schritt1, []), (s1sub1, []), (s1sub1sub, []), (s1sub2, []), (s1sub2sub, []), (s1sub2subsub, []), (schritt2, []) ])
    }
    
    ///recipe prepared for exporting
    func neutralizedForExport() -> Recipe {
        var neutralized = self
        neutralized.inverted = false
        neutralized.isFavorite = false
        return neutralized
    }
    
}

//MARK: - SQL

//MARK: SQL generation
public extension Recipe {
    
    /// define the table columns
    enum Columns {
        public static let id = Column(CodingKeys.id)
        public static let name = Column(CodingKeys.name)
        public static let info = Column(CodingKeys.info)
        public static let isFavorite = Column(CodingKeys.isFavorite)
        public static let difficulty = Column(CodingKeys.difficulty)
        public static let inverted = Column(CodingKeys.inverted)
        public static let times = Column(CodingKeys.times)
        public static let date = Column(CodingKeys.date)
        public static let imageData = Column(CodingKeys.imageData)
        public static let number = Column(CodingKeys.number)
    }
    
    /// Arange the selected columns and lock their order
    ///
    /// Computed rather than stored since GRDB 7: a stored `static let` of
    /// non-Sendable `SQLSelectable` existentials is shared mutable state and
    /// not concurrency-safe.
    /// - Warning: `init(row:)` decodes by numeric index, so the order here
    ///   must stay in sync with the indices used there.
    static var databaseSelection: [any SQLSelectable] {
        [
            Columns.id,
            Columns.name,
            Columns.info,
            Columns.isFavorite,
            Columns.difficulty,
            Columns.inverted,
            Columns.times,
            Columns.date,
            Columns.imageData,
            Columns.number
        ]
    }
}

//MARK: SQL Fetching
public extension Recipe {
    
    ///creates a record from a database row
    init(row: Row) {
        /// For high performance, use numeric indices
        /// that match the order of `Recipe.databaseSelection`
        id = row[0]
        name = row[1]
        info = row[2]
        isFavorite = row[3]
        difficulty = Difficulty(rawValue: row[4]) ?? Difficulty.easy
        inverted = row[5]
        // not `row[6]`, which crashes if the value isn't a number: importing a file with an
        // out of range quantity stored "NaN" up to version 1.4
        times = Decimal.fromDatabaseValue(row[6] as DatabaseValue).flatMap { $0.isNaN ? nil : $0 }
        date = row[7]
        imageData = row[8]
        number = row[9]
    }
}

//MARK: SQL Persistence methods
public extension Recipe {
    /// Update auto-increment id upon succesfull insertion
    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

//TODO: cascade delete

//MARK: SQL Requests
extension DerivableRequest where RowDecoder == Recipe {
    // A request of recipes ordered by number in ascending order.
    ///
    /// For example:
    ///
    ///     let recipes: [Recipe] = try dbWriter.read { db in
    ///         try Recipe.all().orderedByNumber.fetchAll(db)
    ///     }
    public var orderedByNumber: Self {
        order(Recipe.Columns.number, Recipe.Columns.id) // the id keeps the order stable when numbers are equal
    }
    
    /// A request of recipes filtered with `isFavorite == true`
    ///
    /// For example: ii
    ///
    ///```
    ///     let favorites: [Recipe] = try dbWriter.read { db in
    ///         try Recipe.all().filterFavorites: Self
    ///     }
    ///```
    public var filterFavorites: Self {
        filter(Recipe.Columns.isFavorite == true)
    }
}

//MARK: - Association methods
public extension Recipe {
    static let steps = hasMany(Step.self)
    
    static let ingredients = hasMany(Ingredient.self, through: steps, using: Step.ingredients)
}

//MARK: - Schedule formatting
public extension Schedule {

    /// the start date of `step` formatted for display, or "error" if the step isn't part of this schedule
    func formattedStartDate(of step: Step) -> String {
        guard let stepId = step.id, let start = startDate(ofStepWithId: stepId) else {
            return "error"
        }
        return dateFormatter.string(from: start)
    }

    /// `steps` in the order they start. Steps with the same start, or none, keep their order.
    func sortedByStart(_ steps: [Step]) -> [Step] {
        steps.enumerated().sorted { lhs, rhs in
            let lhsStart = lhs.element.id.flatMap(startDate(ofStepWithId:)) ?? .distantFuture
            let rhsStart = rhs.element.id.flatMap(startDate(ofStepWithId:)) ?? .distantFuture
            return (lhsStart, lhs.offset) < (rhsStart, rhs.offset)
        }.map(\.element)
    }
}

//MARK: - Association methods
public extension Recipe {

    var steps: QueryInterfaceRequest<Step> {
        Step.all().orderedByNumber(with: self.id!)
    }
    /// steps of the recipe
    private func steps(reader: DatabaseReader) -> [Step] {
        (try? reader.read { db in
            try? steps.fetchAll(db)
        }) ?? []
    }

    /// total duration of all the steps
    func totalDuration(reader: DatabaseReader) -> Int {
        (try? reader.read { db in
            try totalDuration(db: db)
        }) ?? 0
    }

    /// total duration of all the steps in minutes formatted as a string
    func formattedTotalDuration(reader: DatabaseReader) -> String {
        self.totalDuration(reader: reader).formattedDuration
    }

    /// total duration of all the steps in minutes
    /// - Note: multiple substeps of one step are paralelized
    private func totalDuration(db: Database) throws -> Int {
        var allTimes: Int = 0
        for step in try self.notSubsteps(db: db) {
            allTimes += try step.durationWithSubsteps(db: db).wholeMinutes
        }
        return allTimes
    }

    func compactFormattedTotalDuration(db: Database) throws -> String {
        try totalDuration(db: db).compactForamttedDuration
    }

    /// totalAmount of all ingredients in the recipe
    func totalAmount(db: Database) throws -> Double {
        var summ: Double = 0
        // iterate through all non substeps cause totalMass also uses the substeps
        _ = try self.notSubsteps(db: db).map { summ += try $0.totalMass(db: db)}
        //_ = self.notSubsteps(for: recipeId).map { summ += self.totalMass(for: $0.id!)}
        return summ
    }

    func formattedTotalAmount(db: Database) throws -> String {
        try totalAmount(db: db).formattedMass
    }


    //dough yield
    func totalDoughYield(db: Database) throws -> Double {

        var flourSum = 0.0
        _ = try self.notSubsteps(db: db).map { flourSum += try $0.flourMass(db: db)}

        var waterSum = 0.0
        _ = try self.notSubsteps(db: db).map { waterSum += try $0.waterMass(db: db)}

        guard flourSum != 0 else {
            return 0
        }

        if Bundle.main.preferredLocalizations.first! == "de" {
            return (waterSum/flourSum) * 100 + 100
        } else {
            return (waterSum/flourSum)
        }
    }

    /// dough Yield (waterSum/flourSum) for a given Recipe as a String shorted to 2 decimal points
    func formattedTotalDoughYield(db: Database) throws -> String {
        String(format: "%.2f", try totalDoughYield(db: db))
    }
    
    /// the steps of this recipe as a tree for `ScheduleCalculator`, loaded with a single query
    /// - NOTE: The top-level steps are ordered by number, the substeps of each step by number too.
    ///   The order of substeps doesn't change the schedule because they run in parallel.
    func scheduleNodes(db: Database) throws -> [ScheduleNode] {
        guard let id = self.id else { return [] }
        let steps = try Step.all().orderedByNumber(with: id).fetchAll(db)
        let substepsBySuperStepId = Dictionary(grouping: steps.filter { $0.superStepId != nil }, by: { $0.superStepId! })

        // guards against substep cycles in broken data, which would otherwise recurse forever
        var visitedStepIds = Set<Int64>()
        func node(for step: Step) -> ScheduleNode? {
            guard let stepId = step.id, visitedStepIds.insert(stepId).inserted else { return nil }
            let substeps = (substepsBySuperStepId[stepId] ?? []).compactMap { node(for: $0) }
            return ScheduleNode(stepId: stepId, duration: step.duration, durationRange: step.durationRange, substeps: substeps)
        }

        return steps.filter { $0.superStepId == nil }.compactMap { node(for: $0) }
    }

    /// when each step of this recipe starts, based on `date` and `inverted`
    /// - Parameter windows: times of day to avoid. Flexible durations are chosen to avoid them, see `ScheduleCalculator`.
    /// - Parameter calendar: the calendar whose time zone the windows are in
    func schedule(db: Database, avoiding windows: [TimeWindow] = [], calendar: Calendar = .current) throws -> Schedule {
        ScheduleCalculator.schedule(for: try scheduleNodes(db: db), date: date, inverted: inverted, avoiding: windows, calendar: calendar)
    }

    /// when each step of this recipe starts, based on `date` and `inverted`
    /// - Parameter windows: times of day to avoid. Flexible durations are chosen to avoid them, see `ScheduleCalculator`.
    /// - NOTE: If the steps can't be read, this is an empty schedule that starts and ends at `date`.
    func schedule(reader: DatabaseReader, avoiding windows: [TimeWindow] = []) -> Schedule {
        (try? reader.read { db in
            try schedule(db: db, avoiding: windows)
        }) ?? ScheduleCalculator.schedule(for: [], date: date, inverted: inverted)
    }

    ///starting date
    func startDate(reader: DatabaseReader, avoiding windows: [TimeWindow] = []) -> Date {
        schedule(reader: reader, avoiding: windows).startDate
    }
    
    ///end date
    func endDate(reader: DatabaseReader, avoiding windows: [TimeWindow] = []) -> Date {
        schedule(reader: reader, avoiding: windows).endDate
    }
    
    /// the startDateText for a given Step in this recipe
    func formattedStartDate(for item: Step, reader: DatabaseReader, avoiding windows: [TimeWindow] = []) -> String {
        schedule(reader: reader, avoiding: windows).formattedStartDate(of: item)
    }
    
    /// steps that are no substeps of any other step
    func notSubsteps(reader: DatabaseReader) -> [Step] {
        (try? reader.read { db in
            try? notSubsteps(db: db)
        }) ?? []
    }

    func notSubsteps(db: Database) throws -> [Step] {
        try Step.all().filterNotSubsteps(with: self.id!).fetchAll(db)
    }
    
    //reorderSteps to make sense
    /// - Note: only reads, so it uses a read access (a `DatabaseWriter` is also a `DatabaseReader`);
    ///   a read doesn't wait behind pending writes like `writer.write` did.
    func reorderedSteps(reader: DatabaseReader) -> [Step] {
        (try? reader.read { db in
            try reoderedSteps(db: db)
        }) ?? []
    }

    func reoderedSteps(db: Database) throws -> [Step] {
        var steps = [Step]()
        var number = 0
        _ = try self.notSubsteps(db: db).map { steps.append(contentsOf: try $0.stepsForReordering(db: db, number: &number))}
        return steps.sorted(by: { $0.number < $1.number})
    }
    
    ///text for exporting
    /// - Parameter schedule: the schedule to show; by default the schedule without times to avoid
    func text(roomTemp: Double, scaleFactor: Double, kneadingHeating: Double, reader: DatabaseReader, schedule: Schedule? = nil) -> String {
        let schedule = schedule ?? self.schedule(reader: reader)
        var text = self.formattedName
        text += " "
        
        // timesText needs to be scaled since the text can be requested for 12 pieces when times is only 10 so you need to adjust times with a scaleFactor
        text += timesTextScaled(with: scaleFactor)
        text += "\n"
        
        for step in notSubsteps(reader: reader) {
            text += step.text(schedule: schedule, roomTemp: roomTemp, scaleFactor: scaleFactor, kneadingHeating: kneadingHeating, reader: reader)
        }
        text += Strings.exportEndDate(dateFormatter.string(from: schedule.endDate))
        return text
    }

}

extension Recipe {

    ///duplicate the recipe
    public func duplicate(writer: DatabaseWriter) {
        try? writer.write { db in
            var recipe = self
            let steps = (try? recipe.notSubsteps(db: db)) ?? []

            recipe.id = nil
            // `try` instead of `try!`: a failure rolls back the whole duplicate instead of crashing
            try recipe.insert(db)

            for step in steps {
                try step.duplicate(db: db, with: recipe.id!, superStepId: nil)
            }
        }
    }
}

extension Step {
    func duplicate(db: Database, with recipeId: Int64, superStepId: Int64?) throws {
        var step = self
        let ingredients = (try? step.ingredients(db: db)) ?? []
        let substeps = step.sortedSubsteps(db: db)

        step.id = nil
        step.recipeId = recipeId
        step.superStepId = superStepId
        try step.insert(db)

        for ingredient in ingredients {
            try ingredient.duplicate(db: db, with: step.id!)
        }
        for substep in substeps {
            try substep.duplicate(db: db, with: recipeId, superStepId: step.id!)
        }
    }
}

extension Ingredient {
    func duplicate(db: Database, with stepId: Int64) throws {
        var ingredient = self

        ingredient.id = nil
        ingredient.stepId = stepId
        try ingredient.insert(db)
    }
}
