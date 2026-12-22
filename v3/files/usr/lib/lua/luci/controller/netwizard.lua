local fs = require "nixio.fs"
module("luci.controller.netwizard", package.seeall)

function index()
	if not fs.access("/etc/config/network") then
		return
	end

	entry({"admin", "network", "wizard"}, alias("admin", "network", "wizard", "main"), _("上网向导"), 30).dependent = false
	entry({"admin", "network", "wizard", "main"}, cbi("netwizard"), _("上网向导"), 1)
end
