"""The achievement catalogue, proposed: one place for names and thresholds.

Tiers are difficulty, not position: a tier pays the same XP in every
category, so it means about the same effort everywhere. For someone
training four times a week:

  1 Ore         first week          5 Masterwork  about two years
  2 Ingot       a month             6 Heirloom    about three years
  3 Billet      a season            7 Relic       about five years
  4 Forging     under a year        8 Eternal     exceptional

Server tier keys stay as they are (bronze..diamond) and gain three:
legendary (already in the type), mythic, eternal.
"""

TIER_KEYS = ["bronze", "silver", "gold", "platinum", "diamond", "legendary", "mythic", "eternal"]
TIER_NAMES = ["Ore", "Ingot", "Billet", "Forging", "Masterwork", "Heirloom", "Relic", "Eternal"]
TIER_POINTS = [50, 100, 250, 500, 1000, 2500, 5000, 10000]

# category: (display name, id prefix, unit text, [(metric requirement, imperial requirement or None, name)])
CATALOGUE = {
    "workouts_completed": ("Workouts", "workouts", "workouts", [
        (5, None, "First Five"), (25, None, "Habit Forming"), (50, None, "Fifty Sessions"),
        (150, None, "Part of the Week"), (300, None, "Three Hundred"), (500, None, "Five Hundred"),
        (1000, None, "A Thousand Sessions"), (1500, None, "Built for Life")]),
    "volume_lifted": ("Volume", "volume", "total volume", [
        (20_000, 50_000, "Moving Metal"), (100_000, 250_000, "Stacking Plates"), (500_000, 1_000_000, "Heavy Hauler"),
        (1_000_000, 2_500_000, "Freight Load"), (2_500_000, 5_000_000, "Mountain Mover"),
        (5_000_000, 10_000_000, "Tectonic"), (10_000_000, 25_000_000, "Moved the Earth")]),
    "consistency_streak": ("Streak", "streak", "days the forge stays lit", [
        (7, None, "Struck a Spark"), (14, None, "Kindling"), (30, None, "Banked Coals"), (60, None, "Steady Flame"),
        (100, None, "Forge Fire"), (180, None, "Held the Heat"), (365, None, "Never Went Out"), (1000, None, "Eternal Flame")]),
    "personal_records": ("Records", "prs", "personal records held", [
        (10, None, "New Ground"), (25, None, "Record Setter"), (50, None, "Raising the Bar"),
        (100, None, "PR Machine"), (150, None, "Record Book"), (250, None, "Hall of Records")]),
    "unique_exercises": ("Exercises", "exercises", "different exercises", [
        (5, None, "Explorer"), (10, None, "Branching Out"), (20, None, "Well Rounded"), (35, None, "Full Toolkit"),
        (50, None, "Fifty Movements"), (75, None, "Deep Catalogue"), (100, None, "A Hundred Movements")]),
    "workout_hours": ("Hours trained", "hours", "hours trained", [
        (10, None, "First Ten Hours"), (25, None, "Clocking In"), (50, None, "Fifty Hours"), (100, None, "A Hundred Hours"),
        (250, None, "Time Under the Bar"), (500, None, "Five Hundred Hours"), (1000, None, "A Thousand Hours"),
        (2000, None, "Two Thousand Hours")]),
    "dedication": ("Active weeks", "weeks", "weeks with a workout", [
        (4, None, "Showing Up"), (12, None, "A Season In"), (26, None, "Half a Year"), (52, None, "Year Round"),
        (104, None, "Two Years Strong"), (156, None, "Three Years Strong"), (260, None, "Five Years Strong"),
        (520, None, "A Decade at the Forge")]),
    "early_bird": ("Early bird", "early_bird", "workouts before 8 AM", [
        (5, None, "Dawn Riser"), (15, None, "Morning Regular"), (30, None, "First Light"), (60, None, "Dawn Patrol"),
        (100, None, "Before the Alarm"), (200, None, "Owns the Morning")]),
    "night_owl": ("Night owl", "night_owl", "workouts after 10 PM", [
        (5, None, "Late Lifter"), (15, None, "Night Regular"), (30, None, "Lights On Late"), (60, None, "Midnight Oil"),
        (100, None, "After Hours"), (200, None, "Owns the Night")]),
    "template_mastery": ("Same workout", "template_mastery", "times through one workout", [
        (5, None, "Routine Builder"), (10, None, "Creature of Habit"), (25, None, "Dialed In"),
        (50, None, "Signature Session"), (100, None, "Well-Worn Plan"), (200, None, "Second Nature")]),
    "monthly_warrior": ("Big month", "monthly_warrior", "workouts in one month", [
        (8, None, "Busy Month"), (12, None, "Strong Month"), (16, None, "Big Month"), (20, None, "Packed Month"),
        (25, None, "Relentless Month"), (30, None, "Every Single Day")]),
    "total_distance": ("Distance", "distance", "cardio distance", [
        (10, 5, "First Miles"), (25, 15, "Ground Covered"), (100, 50, "Road Regular"), (250, 150, "Long Road"),
        (500, 300, "Cross Country"), (1000, 600, "Far Horizons"), (2500, 1500, "Coast to Coast")]),
    "cardio_sessions": ("Cardio", "cardio_sessions", "cardio sessions", [
        (5, None, "Cardio Starter"), (15, None, "Heart Pumper"), (30, None, "Steady State"), (60, None, "Engine Room"),
        (100, None, "A Hundred Sessions"), (200, None, "Long Haul"), (365, None, "A Year of Cardio")]),
    "cardio_duration": ("Cardio time", "cardio_duration", "hours of cardio", [
        (5, None, "Getting Moving"), (15, None, "Sweat Session"), (30, None, "Thirty Hours"), (60, None, "Aerobic Base"),
        (100, None, "A Hundred Hours Moving"), (250, None, "Endurance Engine"), (500, None, "Perpetual Motion")]),
}

# What each ladder used to be, for the proposal's "was" column.
WAS = {
    "workouts_completed": [5, 25, 100, 500, 1000], "volume_lifted": [10_000, 100_000, 1_000_000, 10_000_000, 100_000_000],
    "consistency_streak": [7, 30, 100, 365], "personal_records": [25, 50, 100], "unique_exercises": [5, 15, 30, 75, 100],
    "workout_hours": [10, 50, 200, 500, 1000], "dedication": [], "early_bird": [5, 15, 50, 100], "night_owl": [5, 15, 50, 100],
    "template_mastery": [5, 15, 30, 50], "monthly_warrior": [10, 15, 20, 25], "total_distance": [10, 50, 200, 500, 1000],
    "cardio_sessions": [5, 25, 75, 150, 300], "cardio_duration": [5, 25, 100, 250],
}
RENAMED = {"White Heat": "Forge Fire", "Endurance King": "Long Haul", "Night Owl Legend": "After Hours",
           "Ultimate Athlete": "A Hundred Movements", "Fitness Enthusiast": "Fifty Sessions"}

OLD_NAMES = {"Getting Started", "Strong Foundation", "Power Lifter", "Volume Master", "Legendary Lifter", "First Steps",
             "Building Habits", "Fitness Enthusiast", "Workout Warrior", "Training Legend", "Explorer", "Variety Seeker",
             "Movement Master", "Exercise Encyclopedia", "Ultimate Athlete", "Time Starter", "Time Investor", "Time Dedicated",
             "Time Master", "Time Legend", "Struck a Spark", "Banked Coals", "White Heat", "Never Went Out", "Record Setter",
             "Progress Tracker", "PR Machine", "Dawn Riser", "Morning Regular", "Sunrise Warrior", "Dawn Champion", "Late Lifter",
             "Night Regular", "Midnight Grinder", "Night Owl Legend", "Routine Builder", "Creature of Habit", "Template Expert",
             "Routine Master", "Monthly Starter", "Dedicated Month", "Monthly Beast", "Iron Month", "First Mile", "Road Runner",
             "Marathon Runner", "Ultra Runner", "Distance Legend", "Cardio Starter", "Heart Pumper", "Cardio Machine",
             "Endurance King", "Cardio Legend", "Getting Moving", "Sweat Session", "Cardio Devotee", "Endurance Master"}
