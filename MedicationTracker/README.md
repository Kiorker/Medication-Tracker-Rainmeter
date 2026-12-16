# Medication Tracker — Rainmeter Skin

A local-only weekly medication tracker built with Rainmeter and Lua.

Medication Tracker provides a compact daily overview and an expanded weekly checklist, with an integrated medication-management interface.

## Features

- **Compact view:** Displays each active medication and its status for the current day.
- **Expanded view:** Displays a Monday–Sunday checklist with recorded times for each medication.
- **Medication management:** Add and edit medications through the Manage window without manually editing JSON files.
- **Up to 8 active medications:** Archived medications do not count toward the active medication limit.
- **Archive and restore:** Archive medications without permanently deleting them. Restore archived medications when needed.
- **Persistent medication IDs:** Editing, archiving, and restoring medications preserves their IDs and associated history.
- **Dose tracking:** Clicking a day toggles its status; clicking a checked day again can undo the entry.
- **Manual weekly reset:** Reset the current week's tracking while retaining historical records.
- **Local storage:** Medication information and tracking history are stored locally in JSON files.
- **No cloud account or network connection required.**

## Installation

1. Install [Rainmeter](https://www.rainmeter.net/) if it is not already installed.
2. Extract the `MedicationTracker` folder.
3. Place the folder in your Rainmeter Skins directory:

   `%USERPROFILE%\Documents\Rainmeter\Skins\`

   If you use a custom Rainmeter Skins directory, place it there instead.
4. Open Rainmeter's Manage window.
5. Find `MedicationTracker\Compact\Compact.ini` and load it.
6. The Compact view should now appear on your desktop.

## Using the Tracker

### Compact View

- Displays active medications and their current-day tracking status.
- Click **+ ADD** to open the medication-management window and begin adding a medication.
- Click **EXPAND** to open the detailed weekly view.
- Click **REFRESH** to refresh the displayed information.

### Expanded View

- Displays the weekly checklist for each active medication.
- Click a day's checkbox to record a dose.
- Click an already-checked day to undo its entry.
- Use the available navigation and tracking controls to manage the weekly view.
- Open the medication-management window to add, edit, archive, or restore medications.
- Use **COMPACT** to return to the smaller view.

### Managing Medications

The Manage window provides the following functionality:

- Add new medications with a name and dose.
- Select and edit existing medications.
- Archive medications that are no longer active.
- Restore previously archived medications.
- Browse archived medications using the archive list's pagination controls.

Archiving does not permanently delete a medication or its historical records.

The tracker supports a maximum of 8 active medications at a time.

## Data and Privacy

All medication and tracking information is stored locally:

- `@Resources/settings.json` — Tracker configuration and settings.
- `@Resources/data.json` — Medication records and tracking history.

No cloud account or external synchronization is required.

**Back up both JSON files before moving, reinstalling, or making significant changes to the tracker.**

Do not manually change medication IDs if you want to preserve their associated history.

## Notes and Limitations

- The tracker supports up to 8 active medications.
- Weekly resets are manual; the tracker does not automatically reset the week.
- This is a tracking aid, not a dosing recommendation, notification service, or medication reminder system.
- Always follow the instructions provided by your prescriber or pharmacist.

## Project Structure

```text
MedicationTracker/
├── @Resources/
│   ├── data.json
│   ├── settings.json
│   └── Tracker.lua
├── Compact/
│   └── Compact.ini
├── Expanded/
│   └── Expanded.ini
├── Manage/
│   └── Manage.ini
└── README.md
```

## Development

Medication Tracker is built using:

- Rainmeter
- Lua
- Rainmeter INI skin configuration
- Local JSON storage

The project is intended to remain lightweight, locally stored, and easy to customize.