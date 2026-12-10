import Foundation
import SwiftData

public enum ExerciseLibrary {
    public struct Item: Sendable, Equatable {
        public let name: String
        public let category: ExerciseCategory
        public let bodyPart: BodyPart
    }

    /// Built-in exercises, Strong naming style. Format per line: name | category | body part.
    public static let items: [Item] = table.split(separator: "\n").map { line in
        let parts = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        return Item(name: parts[0], category: ExerciseCategory(rawValue: parts[1])!, bodyPart: BodyPart(rawValue: parts[2])!)
    }

    private static let byName: [String: Item] = Dictionary(items.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })

    public static func item(named name: String) -> Item? { byName[name.lowercased()] }

    /// Category from the library, else from a "(Machine)/(Cable)/..." suffix, else machine/other.
    public static func category(for name: String) -> ExerciseCategory {
        if let item = item(named: name) { return item.category }
        let suffixes: [(String, ExerciseCategory)] = [
            ("(barbell)", .barbell), ("(dumbbell)", .dumbbell), ("(machine)", .machine), ("(cable)", .cable),
            ("(assisted)", .assistedBodyweight), ("(weighted)", .weightedBodyweight), ("(kettlebell)", .dumbbell),
            ("(smith machine)", .machine), ("(band)", .machine), ("(bodyweight)", .repsOnly),
        ]
        let lower = name.lowercased()
        return suffixes.first { lower.hasSuffix($0.0) }?.1 ?? .machine
    }

    public static func bodyPart(for name: String) -> BodyPart { item(named: name)?.bodyPart ?? .other }

    /// Gives built-in exercises their stable `libraryKey` (stores from before the key existed: matched by current name,
    /// custom exercises skipped), then inserts library exercises that are not in the store yet. An item counts as present
    /// when an exercise has its key or its name, so a renamed built-in is not added again. Returns how many were added.
    @discardableResult
    public static func seed(into context: ModelContext) throws -> Int {
        let all = try context.fetch(FetchDescriptor<Exercise>())
        for e in all where e.libraryKey == nil && !e.isCustom {
            e.libraryKey = item(named: e.name)?.name
        }
        let names = Set(all.map { $0.name.lowercased() })
        let keys = Set(all.compactMap(\.libraryKey))
        var added = 0
        for item in items where !keys.contains(item.name) && !names.contains(item.name.lowercased()) {
            let e = Exercise(name: item.name, category: item.category, bodyPart: item.bodyPart)
            e.libraryKey = item.name
            context.insert(e)
            added += 1
        }
        try context.save()
        return added
    }

    private static let table = """
    Ab Wheel | repsOnly | core
    Arnold Press (Dumbbell) | dumbbell | shoulders
    Back Extension | weightedBodyweight | back
    Back Extension (Machine) | machine | back
    Ball Slams | repsOnly | fullBody
    Battle Ropes | duration | cardio
    Bench Dip | repsOnly | arms
    Bench Press (Barbell) | barbell | chest
    Bench Press (Cable) | cable | chest
    Bench Press (Dumbbell) | dumbbell | chest
    Bench Press (Smith Machine) | machine | chest
    Bench Press - Close Grip (Barbell) | barbell | arms
    Bent Over One Arm Row (Dumbbell) | dumbbell | back
    Bent Over Row (Barbell) | barbell | back
    Bent Over Row (Dumbbell) | dumbbell | back
    Bicep Curl (Barbell) | barbell | arms
    Bicep Curl (Cable) | cable | arms
    Bicep Curl (Dumbbell) | dumbbell | arms
    Bicep Curl (Machine) | machine | arms
    Bicycle Crunch | repsOnly | core
    Box Jump | repsOnly | legs
    Bulgarian Split Squat | dumbbell | legs
    Cable Crossover | cable | chest
    Cable Crunch | cable | core
    Cable Kickback | cable | legs
    Calf Press on Leg Press | machine | legs
    Calf Raise (Machine) | machine | legs
    Chest Dip | repsOnly | chest
    Chest Dip (Assisted) | assistedBodyweight | chest
    Chest Fly (Dumbbell) | dumbbell | chest
    Chest Fly (Machine) | machine | chest
    Chest Press (Machine) | machine | chest
    Chin Up | repsOnly | back
    Chin Up (Assisted) | assistedBodyweight | back
    Concentration Curl (Dumbbell) | dumbbell | arms
    Crunch | repsOnly | core
    Crunch (Machine) | machine | core
    Cycling | cardio | cardio
    Cycling (Indoor) | cardio | cardio
    Deadlift (Barbell) | barbell | legs
    Deadlift (Dumbbell) | dumbbell | legs
    Deadlift (Trap Bar) | barbell | legs
    Decline Bench Press (Barbell) | barbell | chest
    Decline Crunch | repsOnly | core
    Elliptical Machine | cardio | cardio
    Face Pull (Cable) | cable | shoulders
    Front Raise (Cable) | cable | shoulders
    Front Raise (Dumbbell) | dumbbell | shoulders
    Front Raise (Plate) | machine | shoulders
    Front Squat (Barbell) | barbell | legs
    Glute Ham Raise | repsOnly | legs
    Glute Kickback (Machine) | machine | legs
    Goblet Squat (Kettlebell) | dumbbell | legs
    Good Morning (Barbell) | barbell | legs
    Hack Squat | machine | legs
    Hack Squat (Barbell) | barbell | legs
    Hammer Curl (Cable) | cable | arms
    Hammer Curl (Dumbbell) | dumbbell | arms
    Hanging Knee Raise | repsOnly | core
    Hanging Leg Raise | repsOnly | core
    Hip Abductor (Machine) | machine | legs
    Hip Adductor (Machine) | machine | legs
    Hip Thrust (Barbell) | barbell | legs
    Hip Thrust (Machine) | machine | legs
    Incline Bench Press (Barbell) | barbell | chest
    Incline Bench Press (Dumbbell) | dumbbell | chest
    Incline Chest Fly (Dumbbell) | dumbbell | chest
    Incline Chest Press (Machine) | machine | chest
    Incline Curl (Dumbbell) | dumbbell | arms
    Incline Row (Dumbbell) | dumbbell | back
    Iso-Lateral Chest Press (Machine) | machine | chest
    Iso-Lateral Row (Machine) | machine | back
    Jump Rope | duration | cardio
    Jump Squat | repsOnly | legs
    Kettlebell Swing | dumbbell | fullBody
    Knee Raise (Captain's Chair) | repsOnly | core
    Lat Pulldown (Cable) | cable | back
    Lat Pulldown (Machine) | machine | back
    Lat Pulldown - Close Grip (Cable) | cable | back
    Lat Pulldown - Underhand (Cable) | cable | back
    Lateral Raise (Cable) | cable | shoulders
    Lateral Raise (Dumbbell) | dumbbell | shoulders
    Lateral Raise (Machine) | machine | shoulders
    Leg Extension (Machine) | machine | legs
    Leg Press | machine | legs
    Leg Press (Machine) | machine | legs
    Lunge (Barbell) | barbell | legs
    Lunge (Bodyweight) | repsOnly | legs
    Lunge (Dumbbell) | dumbbell | legs
    Lying Leg Curl (Machine) | machine | legs
    Mountain Climber | repsOnly | core
    Overhead Press (Barbell) | barbell | shoulders
    Overhead Press (Dumbbell) | dumbbell | shoulders
    Overhead Press (Smith Machine) | machine | shoulders
    Pec Deck (Machine) | machine | chest
    Pendlay Row (Barbell) | barbell | back
    Plank | duration | core
    Preacher Curl (Barbell) | barbell | arms
    Preacher Curl (Dumbbell) | dumbbell | arms
    Preacher Curl (Machine) | machine | arms
    Pull Up | repsOnly | back
    Pull Up (Assisted) | assistedBodyweight | back
    Pull Up (Weighted) | weightedBodyweight | back
    Pullover (Dumbbell) | dumbbell | chest
    Push Press | barbell | shoulders
    Push Up | repsOnly | chest
    Rack Pull | barbell | back
    Rear Delt Fly (Cable) | cable | shoulders
    Rear Delt Fly (Dumbbell) | dumbbell | shoulders
    Rear Delt Fly (Machine) | machine | shoulders
    Reverse Crunch | repsOnly | core
    Reverse Curl (Barbell) | barbell | arms
    Reverse Fly (Machine) | machine | shoulders
    Romanian Deadlift (Barbell) | barbell | legs
    Romanian Deadlift (Dumbbell) | dumbbell | legs
    Rowing (Machine) | cardio | cardio
    Running | cardio | cardio
    Running (Treadmill) | cardio | cardio
    Russian Twist | repsOnly | core
    Seated Calf Raise (Machine) | machine | legs
    Seated Leg Curl (Machine) | machine | legs
    Seated Leg Press (Machine) | machine | legs
    Seated Overhead Press (Dumbbell) | dumbbell | shoulders
    Seated Row (Cable) | cable | back
    Seated Row (Machine) | machine | back
    Shoulder Press (Machine) | machine | shoulders
    Shrug (Barbell) | barbell | back
    Shrug (Dumbbell) | dumbbell | back
    Side Plank | duration | core
    Single Leg Romanian Deadlift (Dumbbell) | dumbbell | legs
    Sit Up | repsOnly | core
    Skullcrusher (Barbell) | barbell | arms
    Skullcrusher (Dumbbell) | dumbbell | arms
    Squat (Barbell) | barbell | legs
    Squat (Bodyweight) | repsOnly | legs
    Squat (Dumbbell) | dumbbell | legs
    Squat (Smith Machine) | machine | legs
    Stair Climber | cardio | cardio
    Standing Calf Raise (Dumbbell) | dumbbell | legs
    Standing Calf Raise (Machine) | machine | legs
    Step-up (Dumbbell) | dumbbell | legs
    Stiff Leg Deadlift (Barbell) | barbell | legs
    Straight Arm Pulldown (Cable) | cable | back
    Sumo Deadlift (Barbell) | barbell | legs
    T Bar Row | barbell | back
    Triceps Dip | repsOnly | arms
    Triceps Dip (Assisted) | assistedBodyweight | arms
    Triceps Extension | cable | arms
    Triceps Extension (Cable) | cable | arms
    Triceps Extension (Dumbbell) | dumbbell | arms
    Triceps Extension (Machine) | machine | arms
    Triceps Pushdown (Cable - Straight Bar) | cable | arms
    Upright Row (Barbell) | barbell | shoulders
    Upright Row (Cable) | cable | shoulders
    Walking | cardio | cardio
    Wrist Curl (Barbell) | barbell | arms
    Wrist Curl (Dumbbell) | dumbbell | arms
    Wrist Roller | machine | arms
    """
}
