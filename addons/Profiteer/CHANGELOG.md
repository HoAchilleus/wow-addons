# Changelog

All notable changes to Profiteer. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - unreleased

### Added

- Recipe database for every crafting profession, generated from the game's data
  tables by `tools/recipes.py`.
- Profit calculator: buys each reagent the cheapest way (auction house, vendor,
  or crafting it), takes the auction house cut, and sells bind-on-pickup items
  to a vendor.
