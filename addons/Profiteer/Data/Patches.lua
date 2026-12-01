-- Big patches, kept by hand (unlike the generated Recipes.lua and Items.lua).
-- Prices move around them, so the days just before and after are left out of
-- the sell-timing patterns, and tooltips warn when one is close. Add each one
-- when it's announced: { date = "YYYY-MM-DD", name = "..." }.
-- Patches the game shows up as a new build are noticed without being listed.
local _, ns = ...
ns.Data = ns.Data or {}

ns.Data.Patches = {
	{ date = "2026-12-09", name = "Raid release" },
}
