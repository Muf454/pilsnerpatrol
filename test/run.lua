-- Runs every test file. Usage (from the repo's root): lua5.1 test/run.lua
package.path = "test/?.lua;" .. package.path
local H = require("harness")
for _, file in ipairs({ "test_data", "test_sync", "test_detect", "test_votes_kills", "test_ui", "test_bounty", "test_nearby" }) do
  require(file)
end
os.exit(H.run() and 0 or 1)
