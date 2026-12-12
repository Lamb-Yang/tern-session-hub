--!nonstrict
-- tern-session-hub · host half
-- Only defines the panel block; the window half owns all live state.

local store = require("./lib/store")

tern.block.define("panel", require("./blocks/panel")(store))
