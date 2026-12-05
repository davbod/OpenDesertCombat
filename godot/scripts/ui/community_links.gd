## CommunityLinks — the project links the main menu's link bar offers (GitHub for now;
## Discord and a devlog come later).
##
## The game only ever opens these URLs. They are code constants, never read from a settings
## file or the network, so an edited config can't make the game open an arbitrary address.

class_name CommunityLinks
extends RefCounted

const GITHUB_URL := "https://github.com/davbod/OpenDesertCombat"

## One entry per link: `id` (stable), `name` (the button text), `url`, `description` (tooltip).
const ALL: Array[Dictionary] = [
	{
		"id": "github",
		"name": "GitHub",
		"url": GITHUB_URL,
		"description": "Source code, issues and the roadmap",
	},
]


## True if `url` is one of the links in ALL (the only addresses the game opens).
static func is_known(url: String) -> bool:
	for link in ALL:
		if link["url"] == url:
			return true
	return false
