# Changelog

All notable changes to Two Column Stats. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.1.2] - 2026-12-23

### Fixed

- Item level, GearScore and GearQuest Score rows added by TacoTip and
  GearQuestForever no longer end up behind the top headers or on top of each
  other. They're now shown in the columns as a "Gear" category, with their own
  tooltips. Rows from other addons that can't be shown that way get their own
  space above the columns.

## [1.1.1] - 2026-12-01

### Fixed

- The character window no longer ends up too narrow for the two columns when
  another addon resets its width (such as ReputationGuide). The right-hand column
  and the window's side tabs no longer overlap.

## [1.1.0] - 2026-11-30

### Fixed

- Opening the character window for the first time in combat no longer leaves most
  stats missing. Stats are now read at login and kept up to date while the window
  is closed (on gear and buff changes, and as combat starts), so the window always
  has recent values to show.

## [1.0.1] - 2026-11-23

### Changed

- First release on CurseForge. The addon itself is unchanged from 1.0.0.

## [1.0.0] - 2026-11-20

### Added

- Shows the character sheet's stats in two columns, so nothing needs scrolling.
- Widens the character window to fit, and puts it back on other tabs.
- Extends the stats pane's background art with mirror images, so there are no seams.
- Rows grow to fill the pane, snapped to whole screen pixels so spacing is even.
- In combat, stats the game hides from addons keep their last value instead of disappearing.
- `/tcs` toggles between two columns and the default sheet.
- `/tcs debug` lists the textures at the background crest, for troubleshooting.
