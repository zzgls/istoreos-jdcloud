local fs = require "nixio.fs"
module("luci.controller.wifisetup", package.seeall)

function index()
	if not fs.access("/etc/config/wireless") then
		return
	end

	entry({"admin", "network", "wifisetup"}, alias("admin", "network", "wifisetup", "main"), _("WiFi 快速设置"), 31).dependent = false
	entry({"admin", "network", "wifisetup", "main"}, cbi("wifisetup"), _("WiFi 快速设置"), 1)
end
